package collector

import (
	"context"
	"net"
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
				case ".1.3.6.1.4.1.2011.5.25.195.3.1.10":
					p.Name += ".1"
					p.Type, p.Value = g.Integer, 12500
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
	if sw.SysName != "S5735" || sw.UptimeSec != 45 || sw.PoeTotalW != 12.5 || len(sw.Interfaces) != 1 || sw.Interfaces[0].RxBytes != 1<<50 || !sw.Interfaces[0].Running {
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
