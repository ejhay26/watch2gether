package main

import (
	"context"
	"log"
	"net"
	"os"
	"os/signal"
	"path/filepath"
	"syscall"
	"time"

	"github.com/ejhay26/watch2gether/backend/internal/api"
	"github.com/ejhay26/watch2gether/backend/internal/database"
	"github.com/ejhay26/watch2gether/backend/internal/room"
	"github.com/ejhay26/watch2gether/backend/internal/scraper"
	"github.com/gofiber/fiber/v2"
	"github.com/gofiber/fiber/v2/middleware/cors"
	"github.com/gofiber/fiber/v2/middleware/logger"
	"github.com/gofiber/fiber/v2/middleware/recover"
	"github.com/joho/godotenv"
)

func main() {
	// Load environment variables
	_ = godotenv.Load(".env", "backend/.env", "../.env", "../../.env")
	if exePath, err := os.Executable(); err == nil {
		exeDir := filepath.Dir(exePath)
		_ = godotenv.Load(
			filepath.Join(exeDir, ".env"),
			filepath.Join(exeDir, "..", ".env"),
			filepath.Join(exeDir, "..", "..", ".env"),
		)
	}
	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}

	jwtSecret := os.Getenv("JWT_SECRET")
	if jwtSecret == "" {
		jwtSecret = "watch2gether-jwt-default-development-secret-key"
	}

	dbURL := os.Getenv("DATABASE_URL")

	log.Println("Starting Watch2Gether Server with Batteries-Included Security...")

	// 1. Database Connection (Supabase PostgreSQL or Standalone Mode)
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()

	var db *database.DB
	if dbURL != "" {
		var err error
		db, err = database.Connect(ctx, dbURL)
		if err != nil {
			log.Printf("Notice: Supabase pooler unreachable (%v). Running in zero-cloud standalone mode.", err)
		} else {
			log.Println("Connected to Supabase PostgreSQL pooler successfully.")
			defer db.Close()
		}
	} else {
		log.Println("Zero-Cloud Standalone Mode: running without central database.")
	}

	// 2. Scraper & Multi-Source Providers (TMDB, HiAnime/Ani-Cli, Video & Audio Engines)
	scraperManager := scraper.NewManager("")

	// 3. Room Hub
	roomHub := room.NewHub()

	// 4. Fiber App Setup with Safe Error Handling
	app := fiber.New(fiber.Config{
		AppName:      "Watch2Gether API v1.0.6",
		ServerHeader: "Watch2Gether",
		ErrorHandler: func(c *fiber.Ctx, err error) error {
			code := fiber.StatusInternalServerError
			if e, ok := err.(*fiber.Error); ok {
				code = e.Code
			}
			return c.Status(code).JSON(fiber.Map{
				"error":   err.Error(),
				"status":  code,
				"service": "watch2gether-backend",
			})
		},
	})

	// Batteries-Included Security Stack
	app.Use(recover.New(recover.Config{
		EnableStackTrace: false,
	}))
	app.Use(logger.New())
	app.Use(api.SecurityHeaders())
	app.Use(api.InputSanitizer())
	app.Use(api.RateLimiter(120, 1*time.Minute))
	app.Use(cors.New(cors.Config{
		AllowOrigins:     "*",
		AllowMethods:     "GET,POST,PUT,DELETE,OPTIONS,PATCH",
		AllowHeaders:     "Origin, Content-Type, Accept, Authorization, ngrok-skip-browser-warning, X-Requested-With",
		AllowCredentials: false,
	}))

	// 5. Register Routes
	mediaHandler := api.NewMediaHandler(scraperManager)
	mediaHandler.RegisterRoutes(app)

	roomHandler := room.NewRoomHandler(roomHub)
	roomHandler.RegisterRoutes(app)

	if db != nil {
		authHandler := api.NewAuthHandler(db, jwtSecret)
		authHandler.RegisterRoutes(app)

		historyHandler := api.NewHistoryHandler(db, jwtSecret)
		historyHandler.RegisterRoutes(app)

		settingsHandler := api.NewSettingsHandler(db, jwtSecret)
		settingsHandler.RegisterRoutes(app)
	} else {
		// Standalone zero-cloud auth fallback
		app.Post("/api/v1/auth/login", func(c *fiber.Ctx) error {
			var body struct {
				Username string `json:"username"`
			}
			_ = c.BodyParser(&body)
			if body.Username == "" {
				body.Username = "PeerHost"
			}
			return c.JSON(fiber.Map{
				"token": "peer_token_" + body.Username,
				"user": fiber.Map{
					"id":       "peer_" + body.Username,
					"username": body.Username,
					"email":    body.Username + "@mesh.local",
					"role":     "host",
				},
			})
		})
		app.Post("/api/v1/auth/register", func(c *fiber.Ctx) error {
			var body struct {
				Username string `json:"username"`
			}
			_ = c.BodyParser(&body)
			if body.Username == "" {
				body.Username = "PeerHost"
			}
			return c.JSON(fiber.Map{
				"token": "peer_token_" + body.Username,
				"user": fiber.Map{
					"id":       "peer_" + body.Username,
					"username": body.Username,
					"email":    body.Username + "@mesh.local",
					"role":     "host",
				},
			})
		})
		app.Get("/api/v1/auth/me", func(c *fiber.Ctx) error {
			return c.JSON(fiber.Map{
				"user": fiber.Map{
					"id":       "peer_host",
					"username": "PeerHost",
					"email":    "peer@mesh.local",
					"role":     "host",
				},
			})
		})
	}

	// App Version & In-App Update API
	app.Get("/api/v1/app/version", func(c *fiber.Ctx) error {
		return c.JSON(fiber.Map{
			"version":        "1.1.63",
			"build_number":   63,
			"release_notes":  "Restored search ranking for Obsession (2026) and Ang Probinsyano; default Content & Safety toggle hiding Vivamax/intimate films while keeping 18+ horror & action; native multi-quality HLS tracks with active checkmarks and no-op same-tap; Audio tab Apple subpages; real Stremio + Wyzie subtitle loading with instant cue refresh, 30px default size, and C keybind; desktop bottom volume bar; pinch-zoom detent snaps (1.0x, Fit Screen, 1.5x); faint translucent dark-mode frosted nav highlight, tuned header blur, slide-out Volume HUD, capsule mini-player, frosted filter pills, fixed carousel timer reset, and endless dynamic Home categories.",
			"mandatory":      false,
			"android_apk":    "https://github.com/ejhay26/watch2gether/releases/latest/download/watch2gether-android-universal.apk",
			"windows_setup":  "https://github.com/ejhay26/watch2gether/releases/latest/download/watch2gether-windows-x64-setup.exe",
			"windows_exe":    "https://github.com/ejhay26/watch2gether/releases/latest/download/watch2gether-windows-x64-portable.exe",
			"linux_appimage": "https://github.com/ejhay26/watch2gether/releases/latest/download/watch2gether-linux-x86_64.AppImage",
			"macos_dmg":      "https://github.com/ejhay26/watch2gether/releases/latest/download/watch2gether-macos-universal.dmg",
		})
	})

	// Root Route
	app.Get("/", func(c *fiber.Ctx) error {
		return c.JSON(fiber.Map{
			"app":       "Watch2Gether Server",
			"status":    "running",
			"security":  "batteries-included (rate-limiting, security-headers, input-sanitizer, panic-recovery)",
			"timestamp": time.Now().UTC(),
			"endpoints": fiber.Map{
				"health":    "/api/v1/health",
				"trending":  "/api/v1/trending",
				"search":    "/api/v1/search?q={query}",
				"rooms":     "/api/v1/rooms",
				"websocket": "/ws/room/:roomId",
			},
		})
	})

	// Graceful shutdown handling
	stop := make(chan os.Signal, 1)
	signal.Notify(stop, os.Interrupt, syscall.SIGTERM)

	// Start auxiliary listener on port 8000 (if primary is 8080) so ngrok works whether pointing to 8080 or 8000
	altPort := "8000"
	if port == "8000" {
		altPort = "8080"
	}
	go func() {
		ln, err := net.Listen("tcp", ":"+altPort)
		if err == nil {
			log.Printf("Auxiliary listener active on http://localhost:%s (compatible with ngrok 8000/8080)", altPort)
			_ = app.Listener(ln)
		}
	}()

	go func() {
		log.Printf("Listening on http://localhost:%s", port)
		if err := app.Listen(":" + port); err != nil {
			log.Printf("Server error: %v", err)
		}
	}()

	<-stop
	log.Println("Shutting down server gracefully...")
	_ = app.Shutdown()
	log.Println("Server terminated cleanly.")
}
