package media

import "context"

// RegisterStream exposes a media stream through the local loopback proxy
// and returns the localhost URL plus a release function that frees resources.
func RegisterStream(ctx context.Context, source string, opts StreamOptions, vod bool) (string, func(), error) {
	return localProxy.registerOptions(ctx, source, opts, vod)
}
