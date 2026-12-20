package gles

when ODIN_OS == .Darwin {
	foreign import gl "system:OpenGL.framework"
} else {
	foreign import gl "system:GLESv2"
}

foreign gl {
	glClearColor :: proc(r,g,b,a:f32) ---
	glClear :: proc(mask:u32) ---
	glEnable :: proc(cap:u32) ---
	glDisable :: proc(cap:u32) ---
	glBlendFunc :: proc(src,dst:u32) ---
	glViewport :: proc(x,y,w,h:i32) ---
	glScissor :: proc(x,y,w,h:i32) ---
	glGetError :: proc() -> u32 ---
	glReadPixels :: proc(x,y,w,h:i32, format,kind:u32, pixels:rawptr) ---
	glCreateShader :: proc(kind:u32) -> u32 ---
	glShaderSource :: proc(id:u32,count:i32,src:^cstring,length:^i32) ---
	glCompileShader :: proc(id:u32) ---
	glGetShaderiv :: proc(id,name:u32,value:^i32) ---
	glGetShaderInfoLog :: proc(id:u32,n:i32,length:^i32,log:rawptr) ---
	glDeleteShader :: proc(id:u32) ---
	glCreateProgram :: proc() -> u32 ---
	glAttachShader :: proc(id,shader:u32) ---
	glBindAttribLocation :: proc(id,index:u32,name:cstring) ---
	glLinkProgram :: proc(id:u32) ---
	glGetProgramiv :: proc(id,name:u32,value:^i32) ---
	glUseProgram :: proc(id:u32) ---
	glDeleteProgram :: proc(id:u32) ---
	glGenBuffers :: proc(n:i32,id:^u32) ---
	glDeleteBuffers :: proc(n:i32,id:^u32) ---
	glBindBuffer :: proc(target,id:u32) ---
	glBufferData :: proc(target:u32,size:int,data:rawptr,usage:u32) ---
	glVertexAttribPointer :: proc(id:u32,n:i32,kind:u32,normalize:u8,stride:i32,offset:uintptr) ---
	glEnableVertexAttribArray :: proc(id:u32) ---
	glDrawElements :: proc(mode:u32,count:i32,kind:u32,data:rawptr) ---
	glGenTextures :: proc(n:i32,id:^u32) ---
	glDeleteTextures :: proc(n:i32,id:^u32) ---
	glBindTexture :: proc(target,id:u32) ---
	glTexParameteri :: proc(target,key:u32,value:i32) ---
	glPixelStorei :: proc(key:u32,value:i32) ---
	glTexImage2D :: proc(target:u32,level,internal,w,h,border:i32,format,kind:u32,data:rawptr) ---
	glTexSubImage2D :: proc(target:u32,level,x,y,w,h:i32,format,kind:u32,data:rawptr) ---
}
