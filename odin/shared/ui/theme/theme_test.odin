package theme
import "core:testing"

@(test)
opacity_preserves_alpha :: proc(t: ^testing.T) {
	testing.expect(t, opacity(0x12345600,128) == 0x12345600)
	testing.expect(t, opacity(Blue,128) == alpha(Blue,128))
}
