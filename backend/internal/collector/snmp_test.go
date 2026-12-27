package collector

import (
	"context"
	"net"
	"strconv"
	"testing"
	"time"

	g "github.com/gosnmp/gosnmp"
	"pom/internal/config"
	"pom/internal/model"
)

func TestSNMPSampling(t *testing.T) {
	a := snmpAdapter{}
	now := time.Now()
	rows := table{
		ifTable + "2":   {2: []byte("GE2")},
		ifXTable + "1":  {2: []byte("other"), 7: []byte("GE7")},
		ifXTable + "18": {2: []byte("uplink")},
		ifTable + "8":   {2: 1, 7: 1},
		ifTable + "5":   {7: uint(1000000000)},
		ifXTable + "15": {2: uint(10000)},
		ifXTable + "6":  {2: uint64(1 << 60)},
		ifTable + "10":  {2: uint(1), 7: uint(0xfffffff0)},
		ifTable + "16":  {2: uint(42)},
	}
	p := a.ports(rows, 100, now)
	if len(p) != 2 || p[0].Name != "GE2" || p[0].Alias != "uplink" || p[1].Name != "GE7" || p[1].SpeedMbps != 1000 || p[0].RxBps != 0 {
		t.Fatal(p)
	}
	rows[ifXTable+"6"][2] = uint64(1<<60 + 100)
	rows[ifTable+"16"][2] = uint(62)
	rows[ifTable+"10"][7] = uint(16)
	p = a.ports(rows, 300, now.Add(2*time.Second))
	if p[0].RxBps != 50 || p[0].TxBps != 10 || p[1].RxBps != 16 {
		t.Fatal(p)
	}
	rows[ifTable+"16"][2] = uint(100)
	if a.ports(rows, 1, now.Add(3*time.Second))[0].TxBps != 0 {
		t.Fatal("reboot spike")
	}
}

func TestSNMPPollUDP(t *testing.T) {
	for _, tc := range []struct {
		name  string
		oid   string
		power float64
	}{
		{"Huawei", huaweiPower, 12.5},
		{"standard", mainPower, 15},
		{"unsupported", "", 0},
	} {
		t.Run(tc.name, func(t *testing.T) {
			testSNMPPollUDP(t, tc.oid, tc.power)
		})
	}
}

func testSNMPPollUDP(t *testing.T, powerOID string, wantPower float64) {
	conn, err := net.ListenPacket("udp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	done := make(chan struct{})
	defer func() { conn.Close(); <-done }()
	go func() {
		defer close(done)
		decoder := &g.GoSNMP{Version: g.Version2c}
		buf := make([]byte, 4096)
		for {
			n, peer, e := conn.ReadFrom(buf)
			if e != nil {
				return
			}
			pkt, e := decoder.SnmpDecodePacket(buf[:n])
			if e != nil || pkt.Community != "lab" {
				t.Errorf("request: %v", e)
				return
			}
			pkt.PDUType = g.GetResponse
			for i := range pkt.Variables {
				p := &pkt.Variables[i]
				switch p.Name {
				case systemOID + "5.0", systemOID + "1.0":
					p.Type, p.Value = g.OctetString, []byte("S5735")
				case systemOID + "3.0":
					p.Type, p.Value = g.TimeTicks, uint32(4500)
				case ifTable + "2":
					p.Name += ".1"
					p.Type, p.Value = g.OctetString, []byte("GE1")
				case ifTable + "8":
					p.Name += ".1"
					p.Type, p.Value = g.Integer, 1
				case ifXTable + "6":
					p.Name += ".1"
					p.Type, p.Value = g.Counter64, uint64(1<<50)
				case powerOID:
					p.Name += ".1"
					if powerOID == huaweiPower {
						p.Type, p.Value = g.Integer, 12500
					} else {
						p.Type, p.Value = g.Gauge32, uint32(15)
					}
				case huaweiPower, mainPower:
					p.Type, p.Value = g.NoSuchObject, nil
				default:
					p.Type, p.Value = g.EndOfMibView, nil
				}
			}
			reply, e := pkt.MarshalMsg()
			if e != nil {
				t.Error(e)
				return
			}
			if _, e = conn.WriteTo(reply, peer); e != nil {
				return
			}
		}
	}()
	a := snmpAdapter{device: config.Device{URL: "snmp://" + conn.LocalAddr().String(), SNMP: config.SNMP{Version: "v2c", Community: "lab"}}}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	result, e := a.Poll(ctx)
	if e != nil {
		t.Fatal(e)
	}
	sw := result.(model.Switch)
	if sw.SysName != "S5735" || sw.UptimeSec != 45 || sw.PoeTotalW != wantPower || len(sw.Interfaces) != 1 || sw.Interfaces[0].RxBytes != 1<<50 || !sw.Interfaces[0].Running {
		t.Fatal(sw)
	}
}

func TestV3Settings(t *testing.T) {
	for name, auth := range map[string]g.SnmpV3AuthProtocol{"MD5": g.MD5, "SHA": g.SHA, "SHA256": g.SHA256} {
		for mode, priv := range map[string]g.SnmpV3PrivProtocol{"NONE": g.NoPriv, "AES": g.AES, "DES": g.DES} {
			d := config.Device{ID: "sw", Type: "snmp", URL: "localhost", SNMP: config.SNMP{Version: "v3", Username: "pom", AuthProto: name, AuthPass: "test-auth", PrivProto: mode, PrivPass: "test-priv"}}
			if e := d.Validate(); e != nil {
				t.Fatal(e)
			}
			a := snmpAdapter{device: d}
			c := a.client(context.Background())
			usm := c.SecurityParameters.(*g.UsmSecurityParameters)
			if c.Version != g.Version3 || c.Port != 161 || usm.AuthenticationProtocol != auth || usm.PrivacyProtocol != priv || usm.UserName != "pom" || (c.MsgFlags == g.AuthPriv) != (mode != "NONE") {
				t.Fatal(name, mode)
			}
		}
	}
}

func TestSNMPPortNames(t *testing.T) {
	rows := table{
		ifTable + "2": {
			0: []byte("invalid"), 3: []byte("  "), 4: []byte("NULL0"), 5: []byte("N/A"),
			8: []byte("GE8\x00"), 9: []byte(" GE8 "), 12: []byte("Ethernet"), 14: []byte("Ethernet"),
		},
		ifXTable + "1": {2: []byte("GE2"), 5: []byte("GE5"), 12: []byte("GE12"), 14: []byte("GE14")},
	}
	var a snmpAdapter
	ports := a.ports(rows, 1, time.Now())
	want := []int{2, 5, 8, 12, 14}
	if len(ports) != len(want) {
		t.Fatal(ports)
	}
	for i, index := range want {
		if ports[i].Index != index || ports[i].Name != "GE"+strconv.Itoa(index) {
			t.Fatal(ports)
		}
	}
}

func TestSNMPPartialPower(t *testing.T) {
	for _, tc := range []struct {
		name                string
		index               string
		portsErr, groupsErr error
		port, total         float64
	}{
		{"unmatched index", "99", nil, nil, 0, 19},
		{"partial ports", "1", context.DeadlineExceeded, nil, 5.5, 19},
		{"both partial", "1", context.DeadlineExceeded, context.DeadlineExceeded, 5.5, 5.5},
	} {
		t.Run(tc.name, func(t *testing.T) {
			sw := model.Switch{Interfaces: []model.Port{{Index: 1}, {Index: 2}}}
			readPower(func(oid string, visit g.WalkFunc) error {
				if oid == huaweiPower {
					visit(g.SnmpPDU{Name: oid + "." + tc.index, Type: g.Integer, Value: 5500})
					visit(g.SnmpPDU{Name: oid + ".2", Type: g.Integer, Value: -1})
					return tc.portsErr
				}
				visit(g.SnmpPDU{Name: oid + ".1", Type: g.Gauge32, Value: uint(8)})
				visit(g.SnmpPDU{Name: oid + ".2", Type: g.Gauge32, Value: uint(11)})
				return tc.groupsErr
			}, &sw)
			if sw.PoeTotalW != tc.total || sw.Interfaces[0].PoeW != tc.port || sw.Interfaces[1].PoeW != 0 {
				t.Fatal(sw)
			}
		})
	}
}

func TestSwitchTraffic(t *testing.T) {
	sw := model.Switch{Interfaces: []model.Port{
		{Name: "GE1/0/1", Type: "6", RxBps: 12, TxBps: 34, RxBytes: 120, TxBytes: 340},
		{Name: "10GE1/0/2", RxBps: 1, TxBps: 2, RxBytes: 10, TxBytes: 20},
	}}
	for _, p := range []model.Port{
		{Name: "local", Type: "24"}, {Name: "lag", Type: "161"}, {Name: "Lo0"},
		{Name: "LoopBack0"}, {Name: "Vlanif1", Type: "6"}, {Name: "Eth-Trunk1"},
		{Name: "GE1/0/1.100"}, {Name: "Tunnel0"}, {Name: "bridge0"},
	} {
		p.RxBps, p.TxBps, p.RxBytes, p.TxBytes = 100, 200, 300, 400
		sw.Interfaces = append(sw.Interfaces, p)
	}
	s := summarize(model.Device{Type: "snmp", Online: true}, sw, []model.Preference{{Name: "Vlanif1", Pinned: true}})
	if s.Rx != 13 || s.Tx != 36 || s.In != 130 || s.Out != 360 || len(s.Pinned) != 1 || s.Pinned[0]["rx_bps"] != 100.0 {
		t.Fatal(s)
	}
	m, _ := metrics(sw)
	if m["net_rx_bps"] != s.Rx || m["net_tx_bps"] != s.Tx || m["snmp.iface.Vlanif1.tx_bps"] != 200 {
		t.Fatal(m)
	}
	offline := summarize(model.Device{Type: "snmp"}, sw, nil)
	if offline.Rx != 0 || offline.Tx != 0 || offline.In != s.In || offline.Out != s.Out {
		t.Fatal(offline)
	}
}
