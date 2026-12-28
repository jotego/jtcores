package capture

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"strconv"
	"time"

	"jtutil/picorom"
)

type Options struct {
	Base     int
	Duration time.Duration
	Send     string
}

type Result struct {
	Serial string          `json:"serial"`
	Image  string          `json:"image_sha256"`
	Events []picorom.Event `json:"events"`
}

func Run(ctx context.Context, lab *picorom.Lab, name string, image []byte, opt Options) (res Result, err error) {
	u, e := picorom.FindUnit(lab, name)
	if e != nil {
		return res, e
	}
	if e = u.Usable(); e != nil {
		return res, e
	}
	if e = opt.validate(u, image); e != nil {
		return res, e
	}
	link, e := picorom.OpenDevice(u.UsbDevice)
	if e != nil {
		return res, e
	}
	defer link.Close()
	data, e := link.Read(0, len(image))
	if e != nil {
		return res, e
	}
	if e = opt.verify(image, data); e != nil {
		return res, e
	}
	if e = ctx.Err(); e != nil {
		return res, e
	}
	res.Serial = u.Serial
	res.Image = picorom.Sha(image)
	if e = link.CommsStart(opt.Base); e != nil {
		return res, e
	}
	defer func() { err = errors.Join(err, link.CommsEnd()) }()
	if opt.Send != "" {
		if e = link.Send([]byte(opt.Send)); e != nil {
			return res, e
		}
	}
	deadline := time.NewTimer(opt.Duration)
	defer deadline.Stop()
	tick := time.NewTicker(20 * time.Millisecond)
	defer tick.Stop()
	for {
		select {
		case <-ctx.Done():
			return res, ctx.Err()
		case <-deadline.C:
			if len(res.Events) == 0 {
				return res, errors.New("no recorded accesses during capture")
			}
			return res, nil
		case <-tick.C:
			if _, e = link.Poll(); e != nil {
				return res, e
			}
			snap, e := link.Events(opt.Base)
			if e != nil {
				return res, e
			}
			if e = res.merge(snap); e != nil {
				return res, e
			}
		}
	}
}

func (opt Options) validate(u picorom.Unit, image []byte) error {
	if !u.Recorder || u.RomEnable != "1" {
		return fmt.Errorf("%s requires a running ROM and diagnostic recorder", u.Name)
	}
	mask, e := strconv.ParseUint(u.AddrMask, 0, 32)
	if e != nil || uint64(len(image)) != mask+1 || len(image) > 262144 {
		return fmt.Errorf("expected a full image for address mask %s", u.AddrMask)
	}
	if opt.Base < 0 || opt.Base%1024 != 0 || opt.Base > len(image)-1024 {
		return errors.New("choose a 1 KiB aligned window inside the image")
	}
	if opt.Duration < 100*time.Millisecond || opt.Duration > time.Minute || len(opt.Send) > 1 {
		return errors.New("use 100ms to 1m and at most one command byte")
	}
	if !bytes.Equal(image[opt.Base:opt.Base+1024], bytes.Repeat([]byte{0xff}, 1024)) {
		return errors.New("capture requires an unused 1 KiB FF window")
	}
	return nil
}

func (opt Options) verify(image, data []byte) error {
	base := opt.Base
	if len(data) != len(image) || !bytes.Equal(data[:base], image[:base]) || !bytes.Equal(data[base+1024:], image[base+1024:]) {
		return errors.New("loaded ROM differs from the diagnostic image")
	}
	if !bytes.Equal(data[base:base+1024], image[base:base+1024]) && !(string(data[base:base+4]) == "PICO" && data[base+4] == 0) {
		return errors.New("communications window is busy or contains other data")
	}
	return nil
}

func (res *Result) merge(s picorom.EventSnapshot) error {
	if !s.Session || !s.Active || s.CaptureStopped || s.DroppedBytes != 0 || s.Count < len(res.Events) {
		return errors.New("lost session, capture stopped or FIFO overflow")
	}
	for _, ev := range s.Events {
		if ev.Sequence < len(res.Events) {
			continue
		}
		if ev.Sequence != len(res.Events) {
			return fmt.Errorf("missing event %d", len(res.Events))
		}
		res.Events = append(res.Events, ev)
	}
	if len(res.Events) != s.Count {
		return errors.New("incomplete event history")
	}
	return nil
}
