//go:build !darwin && !windows

package media

const (
	fragStartBack = 0    // ms
	fragStartHold = 2000 // ms
)

// SupportsHEVCHardware reports true on Android arm64 devices (MediaCodec HEVC).
func SupportsHEVCHardware() bool { return true }

// SupportsAV1Hardware returns false so Bilibili prefers universally supported H.264/HEVC tracks.
func SupportsAV1Hardware() bool { return false }
