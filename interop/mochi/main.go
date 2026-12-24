// A mochi-mqtt broker without access rules, for interop/mochi.sh. Usage: broker ADDRESS
package main

import (
	"log"
	"os"

	mqtt "github.com/mochi-mqtt/server/v2"
	"github.com/mochi-mqtt/server/v2/hooks/auth"
	"github.com/mochi-mqtt/server/v2/listeners"
	"github.com/mochi-mqtt/server/v2/packets"
)

// Version 2.7.9 answers a publish at QoS 1 with reason 1, which PUBACK does not have (MQTT 5, 3.4.2.1).
// Our client hangs up on that.
type puback struct{ mqtt.HookBase }

func (h *puback) ID() string { return "puback" }

func (h *puback) Provides(b byte) bool { return b == mqtt.OnPacketEncode }

func (h *puback) OnPacketEncode(_ *mqtt.Client, pk packets.Packet) packets.Packet {
	if pk.FixedHeader.Type == packets.Puback && pk.ReasonCode == 1 {
		pk.ReasonCode = 0
	}
	return pk
}

func main() {
	s := mqtt.New(&mqtt.Options{})
	for _, h := range []mqtt.Hook{new(auth.AllowHook), new(puback)} {
		if err := s.AddHook(h, nil); err != nil {
			log.Fatal(err)
		}
	}
	if err := s.AddListener(listeners.NewTCP(listeners.Config{ID: "t", Address: os.Args[1]})); err != nil {
		log.Fatal(err)
	}
	if err := s.Serve(); err != nil {
		log.Fatal(err)
	}
	select {}
}
