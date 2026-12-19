package collector

import (
	"context"
	"errors"

	"pom/internal/model"
)

type pve struct{ *remote }

const pveBase = "/api2/json"

func (p *pve) Poll(ctx context.Context) (any, error) {
	v, e := p.get(ctx, pveBase+"/cluster/resources")
	if e != nil {
		return nil, e
	}
	rows := arr(obj(v)["data"])
	if rows == nil {
		return nil, errors.New("invalid PVE response")
	}
	c := model.Cluster{Nodes: []model.Node{}, Resources: []model.Resource{}, Storages: []M{}}
	for _, row := range rows {
		x := obj(row)
		node := str(x["node"])
		kind := str(x["type"])
		switch kind {
		case "node":
			n := model.Node{
				Name:      node,
				Status:    str(x["status"]),
				CPUPct:    num(x["cpu"]) * 100,
				MemUsed:   integer(x["mem"]),
				MemTotal:  integer(x["maxmem"]),
				DiskUsed:  integer(x["disk"]),
				DiskTotal: integer(x["maxdisk"]),
				Uptime:    integer(x["uptime"]),
				LoadAvg:   []float64{},
			}
			if n.Status == "online" {
				s, err := p.get(ctx, pveBase+"/nodes/"+esc(node)+"/status")
				if err != nil {
					return nil, err
				}
				d := obj(obj(s)["data"])
				for _, l := range arr(d["loadavg"]) {
					n.LoadAvg = append(n.LoadAvg, num(l))
				}
				if m := obj(d["memory"]); m != nil {
					n.MemUsed = integer(m["used"])
					n.MemTotal = integer(m["total"])
				}
				if m := obj(d["rootfs"]); m != nil {
					n.DiskUsed = integer(m["used"])
					n.DiskTotal = integer(m["total"])
				}
				if d["cpu"] != nil {
					n.CPUPct = num(d["cpu"]) * 100
				}
			}
			c.Nodes = append(c.Nodes, n)
		case "qemu", "lxc":
			c.Resources = append(c.Resources, model.Resource{
				VMID:      integer(x["vmid"]),
				Name:      str(x["name"]),
				Type:      kind,
				Node:      node,
				Status:    str(x["status"]),
				CPUPct:    num(x["cpu"]) * 100,
				MemUsed:   integer(x["mem"]),
				MemTotal:  integer(x["maxmem"]),
				NetIn:     integer(x["netin"]),
				NetOut:    integer(x["netout"]),
				DiskRead:  integer(x["diskread"]),
				DiskWrite: integer(x["diskwrite"]),
				Uptime:    integer(x["uptime"]),
			})
		case "storage":
			c.Storages = append(c.Storages, x)
		}
	}
	return c, nil
}

func (p *pve) Do(ctx context.Context, c Command) (any, error) {
	return p.request(ctx, "POST", pveBase+"/nodes/"+esc(c.Node)+"/"+c.Kind+"/"+c.VMID+"/status/"+str(c.Body["action"]), nil)
}
