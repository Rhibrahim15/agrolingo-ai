package middleware

import (
	"net/http"
	"strconv"

	"github.com/labstack/echo/v4"
)

// ConcurrencyLimit bounds in-flight API requests before authentication and provider work.
func ConcurrencyLimit(maxConcurrent int) echo.MiddlewareFunc {
	if maxConcurrent < 1 {
		maxConcurrent = 1
	}
	semaphore := make(chan struct{}, maxConcurrent)

	return func(next echo.HandlerFunc) echo.HandlerFunc {
		return func(c echo.Context) error {
			select {
			case semaphore <- struct{}{}:
				defer func() { <-semaphore }()
				return next(c)
			default:
				c.Response().Header().Set("Retry-After", strconv.Itoa(5))
				return c.JSON(http.StatusServiceUnavailable, map[string]string{
					"error": "The service is handling too many requests. Please try again shortly.",
				})
			}
		}
	}
}
