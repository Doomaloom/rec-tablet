package host

import "core:image/png"
import "core:os"
import "../../platform/files"
import "../../platform/gles"
import "../../platform/sdl"

// Read the back buffer before swap and convert GLES bottom-up rows to PNG.
screenshot :: proc(w: ^sdl.Window,path: string) -> string {
	width,height := int(w.width),int(w.height)
	if width<=0 || height<=0 { return "Screenshot drawable unavailable" }
	raw := make([dynamic]byte,width*height*4)
	pixels := transmute([][4]byte)raw[:]
	defer delete(raw)
	gles.glReadPixels(0,0,w.width,w.height,0x1908,0x1401,raw_data(pixels))
	if gles.glGetError()!=0 { return "Reading framebuffer failed" }
	visible := false
	for p in pixels { if p!=pixels[0] { visible=true; break } }
	if !visible { return "Screenshot was blank" }
	for y in 0..<height/2 {
		for x in 0..<width {
			i,j := y*width+x,(height-1-y)*width+x
			pixels[i],pixels[j] = pixels[j],pixels[i]
		}
	}
	img := png.Image{width=width,height=height,channels=4,depth=8,pixels=raw}
	buf: [dynamic]byte
	defer delete(buf)
	if png.save_to_buffer(&buf,&img)!=nil { return "Encoding screenshot failed" }
	if dir:=os.dir(path); dir!="" {
		if status:=os.make_directory_all(dir,{.Read_User,.Write_User,.Execute_User}); status!=nil && status!=.Exist {
			return "Cannot create screenshot folder"
		}
	}
	if files.write_atomic(path,buf[:])!=nil { return "Writing screenshot failed" }
	return ""
}
