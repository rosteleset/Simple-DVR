package main

import (
	"context"
	"flag"
	"log"
	"os"
	"os/signal"
	"syscall"

	"sesameware.com/sesame-dvr-edge-agent/internal/agent"
)

func main() {
	configPath := flag.String("config", "/etc/sesame-dvr-edge-agent/config.json", "path to agent config JSON")
	flag.Parse()

	app, err := agent.New(*configPath)
	if err != nil {
		log.Fatalf("init agent: %v", err)
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	if err := app.Run(ctx); err != nil && err != context.Canceled {
		log.Fatalf("agent stopped: %v", err)
	}
}
