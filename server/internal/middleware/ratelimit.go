package middleware

import (
	"net/http"
	"strconv"
	"sync"
	"time"

	"github.com/Rhibrahim15/agrolingo-ai/server/internal/auth"
	"github.com/labstack/echo/v4"
)

const (
	rateLimitCleanupInterval = time.Minute
	maxTrackedRateLimitUsers = 50_000
)

type rateWindow struct {
	started time.Time
	count   int
}

type UserRateLimiter struct {
	mu           sync.Mutex
	windows      map[string]rateWindow
	limit        int
	window       time.Duration
	lastCleanup  time.Time
	maxEntries   int
}

func NewUserRateLimiter(limit int, window time.Duration) *UserRateLimiter {
	if limit < 1 {
		limit = 1
	}
	if window <= 0 {
		window = time.Minute
	}
	return &UserRateLimiter{
		windows:    make(map[string]rateWindow),
		limit:      limit,
		window:     window,
		maxEntries: maxTrackedRateLimitUsers,
	}
}

func (l *UserRateLimiter) cleanupExpired(now time.Time) {
	if !l.lastCleanup.IsZero() && now.Sub(l.lastCleanup) < rateLimitCleanupInterval {
		return
	}

	for userID, entry := range l.windows {
		if now.Sub(entry.started) >= l.window {
			delete(l.windows, userID)
		}
	}
	l.lastCleanup = now
}

func (l *UserRateLimiter) Middleware(next echo.HandlerFunc) echo.HandlerFunc {
	return func(c echo.Context) error {
		user, ok := auth.UserFromContext(c)
		if !ok {
			return c.JSON(http.StatusUnauthorized, map[string]string{"error": "Authentication required."})
		}

		now := time.Now()
		l.mu.Lock()
		l.cleanupExpired(now)

		entry, exists := l.windows[user.ID]
		if !exists && len(l.windows) >= l.maxEntries {
			l.mu.Unlock()
			return c.JSON(http.StatusServiceUnavailable, map[string]string{"error": "Request protection is temporarily unavailable. Please try again shortly."})
		}
		if !exists || now.Sub(entry.started) >= l.window {
			entry = rateWindow{started: now}
		}
		if entry.count >= l.limit {
			retryAfter := int(l.window.Seconds() - now.Sub(entry.started).Seconds())
			if retryAfter < 1 {
				retryAfter = 1
			}
			l.mu.Unlock()
			c.Response().Header().Set("Retry-After", strconv.Itoa(retryAfter))
			return c.JSON(http.StatusTooManyRequests, map[string]string{"error": "Request limit reached. Please wait and try again."})
		}
		entry.count++
		l.windows[user.ID] = entry
		l.mu.Unlock()

		return next(c)
	}
}
