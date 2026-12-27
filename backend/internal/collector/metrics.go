package collector

import "pom/internal/model"

func metrics(v any) (map[string]float64, *model.NAS) {
	m := map[string]float64{}
	memory := func(used, total int64) {
		m["mem_used_bytes"] = float64(used)
		m["mem_total_bytes"] = float64(total)
		m["mem_pct"] = pct(used, total)
	}
	network := func(a []model.Interface, prefix string) {
		for _, i := range a {
			m[prefix+i.Name+".rx_bps"] = i.RxBps
			m[prefix+i.Name+".tx_bps"] = i.TxBps
			m["net_rx_bps"] += i.RxBps
			m["net_tx_bps"] += i.TxBps
		}
	}
	switch t := v.(type) {
	case model.Cluster:
		var used, total int64
		for _, n := range t.Nodes {
			k := "pve.node." + n.Name + "."
			m[k+"cpu_pct"] = n.CPUPct
			m[k+"mem_pct"] = pct(n.MemUsed, n.MemTotal)
			m["cpu_pct"] = max(m["cpu_pct"], n.CPUPct)
			m["disk_pct"] = max(m["disk_pct"], pct(n.DiskUsed, n.DiskTotal))
			used += n.MemUsed
			total += n.MemTotal
			m["uptime_sec"] = max(m["uptime_sec"], float64(n.Uptime))
			if len(n.LoadAvg) > 0 {
				m["load_1m"] += n.LoadAvg[0]
			}
		}
		memory(used, total)
	case model.NAS:
		memory(t.MemUsed, t.MemTotal)
		m["cpu_pct"] = t.CPUPct
		m["uptime_sec"] = float64(t.UptimeSec)
		for _, p := range t.Pools {
			m["truenas.pool."+p.Name+".used_pct"] = p.UsedPct
			m["disk_pct"] = max(m["disk_pct"], p.UsedPct)
		}
		return m, &t
	case model.Switch:
		m["uptime_sec"] = float64(t.UptimeSec)
		m["poe_total_w"] = t.PoeTotalW
		for _, p := range t.Interfaces {
			m["snmp.iface."+p.Name+".rx_bps"] = p.RxBps
			m["snmp.iface."+p.Name+".tx_bps"] = p.TxBps
			if !virtualSwitchPort(p) {
				m["net_rx_bps"] += p.RxBps
				m["net_tx_bps"] += p.TxBps
			}
		}
	case model.Router:
		memory(t.MemUsed, t.MemTotal)
		m["cpu_pct"] = t.CPULoad
		m["temp_c"] = t.TempC
		network(t.Interfaces, "mikrotik.iface.")
	case model.Wrt:
		memory(t.MemUsed, t.MemTotal)
		m["uptime_sec"] = float64(t.UptimeSec)
		m["temp_c"] = t.TempC
		if len(t.Load) > 0 {
			m["load_1m"] = t.Load[0]
		}
		network(t.Interfaces, "openwrt.iface.")
	case model.Clash:
		m["openclash.up_bps"] = t.UpBps
		m["openclash.down_bps"] = t.DownBps
		m["openclash.connections"] = float64(t.ConnectionsCount)
		m["mem_used_bytes"] = float64(t.MemoryBytes)
	}
	return m, nil
}
