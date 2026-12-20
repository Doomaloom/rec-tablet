package fonts

import "core:testing"
import "../gles"
import "../sdl"

@(test)
offscreen :: proc(t: ^testing.T) {
	w: sdl.Window
	if err := sdl.open(&w, false); err != "" { testing.expect(t, false, err); return }
	defer sdl.close(&w)
	r := new(gles.Renderer)
	defer free(r)
	if err := gles.init(r); err != "" { testing.expect(t, false, err); return }
	defer gles.destroy(r)
	c := new(Cache)
	defer free(c)
	if err := init(c, r); err != "" { testing.expect(t, false, err); return }
	defer destroy(c)
	for _ in 0..<2 {
		gles.begin(r, w.width, w.height, 0x000000ff)
		gles.rect(r, 0, 0, 60, 60, 20, 0xff0000ff)
		gles.clip(r, 30, 0, 30, 60)
		gles.rect(r, 0, 0, 60, 60, 0, 0x00ff00ff)
		gles.unclip(r)
		gles.rect(r, 60, 0, 20, 20, 5, 0xffffffff, 1)
		testing.expect(t, measure(c, "José · swimming", 24) > 100)
		draw(c, "José · swimming", 80, 0, 24, 0xffffffff)
		draw(c, "Rubik", 80, 35, 20, 0xffffffff, true)
		testing.expect(t, gles.end(r) == "")
		testing.expect(t, c.shapes == 2 && r.batches == 3)
		pixels: [60][300][4]u8
		gles.glReadPixels(0, 540, 300, 60, 0x1908, 0x1401, &pixels)
		testing.expect(t, pixels[59][0][0] == 0)
		testing.expect(t, pixels[50][60][0] == 255 && pixels[50][70][0] == 0)
		testing.expect(t, pixels[30][20][0] == 255 && pixels[30][40][1] == 255)
		ink: int
		for &row in pixels {
			for pixel in row[80:] {
				if pixel[2] > 128 { ink += 1 }
			}
		}
		testing.expect(t, ink > 400)
		sdl.swap(&w)
	}
}

@(test)
mixed_checkmark :: proc(t: ^testing.T) {
	r := new(gles.Renderer)
	defer free(r)
	c := new(Cache)
	defer free(c)
	if err := init(c,r); err != "" { testing.expect(t,false,err); return }
	defer destroy(c)
	for bold in ([2]bool{false,true}) {
		w := measure(c,"A✓B",20,bold)
		testing.expect(t,w == measure(c,"A",20,bold)+measure(c,"B",20,bold)+20)
		draw(c,"✓",0,0,20,0xffffffff,bold)
	}
	testing.expect(t,r.count == 4 && c.uploads == 0)
}

@(test)
colliding_runs_stay_warm :: proc(t: ^testing.T) {
	r:=new(gles.Renderer)
	defer free(r)
	c:=new(Cache)
	defer free(c)
	if err:=init(c,r); err!="" { testing.expect(t,false,err); return }
	defer destroy(c)
	// All four strings hash to slot 117 at 20 px, regular weight.
	labels:=[4]string{"29","230","285","348"}
	widths: [4]f32
	for label,i in labels { widths[i]=measure(c,label,20) }
	for _ in 0..<200 {
		for label,i in labels { testing.expect(t,measure(c,label,20)==widths[i]) }
	}
	testing.expect(t,c.shapes==len(labels))
}

@(test)
high_bit_run_hash :: proc(t: ^testing.T) {
	c := new(Cache)
	defer free(c)
	// "Swim" at 16 px hashes to 0xd3ef65ac, negative as a signed 32-bit int.
	c.sizes[0] = 16
	run := &c.runs[0xac]
	run.stamp, run.size, run.length, run.width = 1, 16, 4, 42
	copy(run.text[:], transmute([]u8)string("Swim"))
	testing.expect(t, measure(c, "Swim", 16) == 42)
}
