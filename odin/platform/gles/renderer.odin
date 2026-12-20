package gles

import "core:fmt"
import "core:math"

ATLAS :: 1024
LIMIT :: 2048
TEXTURE :: 0x0DE1
ALPHA :: 0x1906
BYTE :: 0x1401
ARRAY :: 0x8892
ELEMENT :: 0x8893
SCISSOR :: 0x0C11

Vertex :: struct {
	x,y,u,v: f32,
	hx,hy,r,border: f32,
	color: [4]u8,
}

Renderer :: struct {
	rotation: Rotation,
	program,vbo,ibo,texture: u32,
	vertices: [LIMIT*4]Vertex,
	count: int,
	sx,sy: f32,
	err: string,
	batches,quads: int,
}

compile :: proc(kind:u32, src:cstring) -> u32 {
	id := glCreateShader(kind)
	source := src
	glShaderSource(id,1,&source,nil)
	glCompileShader(id)
	ok:i32
	glGetShaderiv(id,0x8B81,&ok)
	if ok == 0 {
		log:[1024]u8
		glGetShaderInfoLog(id,len(log),nil,&log)
		fmt.eprintln(cstring(&log[0]))
		glDeleteShader(id)
		return 0
	}
	return id
}

when ODIN_OS == .Darwin {
	SHADER_VERSION :: "#version 120\n"
	FRAGMENT_PRECISION :: ""
	VARYINGS :: `
varying vec2 uv;
varying vec4 box;
varying vec4 color;
`
} else {
	SHADER_VERSION :: ""
	FRAGMENT_PRECISION :: "precision mediump float;\n"
	VARYINGS :: `
varying mediump vec2 uv;
varying mediump vec4 box;
varying lowp vec4 color;
`
}

// Shape radius < 0 selects atlas coverage, 0 is a solid rectangle.
init :: proc(r:^Renderer) -> (err:string) {
	defer if err != "" { destroy(r) }
	when ODIN_OS == .Darwin {
		// SDL may query GL_MAJOR_VERSION, leaving GL_INVALID_ENUM on GL 2.1.
		// Clear context creation errors before checking our own GL calls.
		for glGetError() != 0 {}
	}
	vs := compile(0x8B31,SHADER_VERSION + `
attribute vec4 point;
attribute vec4 shape;
attribute vec4 tint;
` + VARYINGS + `
void main(){
 gl_Position=vec4(point.xy*vec2(1.0/512.0,-1.0/300.0)+vec2(-1.,1.),0.,1.);
 uv=point.zw; box=shape; color=tint;
}`)
	if vs == 0 { return "GLES vertex shader failed" }
	defer glDeleteShader(vs)
	fs := compile(0x8B30,SHADER_VERSION + FRAGMENT_PRECISION + VARYINGS + `
uniform sampler2D atlas;
void main(){
 float a=1.;
 if(box.z<0.) a=texture2D(atlas,uv).a;
 else if(box.w>0.) {
   // Subtract the inset rounded box to leave the background visible.
   vec2 q=abs(uv)-box.xy;
   vec2 outer=q+box.z;
   float outerD=length(max(outer,0.))+min(max(outer.x,outer.y),0.)-box.z;
   float innerRadius=max(0.,box.z-box.w);
   vec2 inner=q+box.w+innerRadius;
   float d=length(max(inner,0.))+min(max(inner.x,inner.y),0.)-innerRadius;
   a=clamp(0.5-outerD,0.,1.)-clamp(0.5-d,0.,1.);
 }
 else if(box.z>0.) {
   vec2 q=max(abs(uv)-box.xy+box.z,0.);
   a=clamp(box.z+0.5-length(q),0.,1.);
 }
 gl_FragColor=vec4(color.rgb,color.a*a);
}`)
	if fs == 0 { return "GLES fragment shader failed" }
	defer glDeleteShader(fs)
	p := glCreateProgram()
	r.program = p
	glAttachShader(p,vs)
	glAttachShader(p,fs)
	glBindAttribLocation(p,0,"point")
	glBindAttribLocation(p,1,"shape")
	glBindAttribLocation(p,2,"tint")
	glLinkProgram(p)
	ok:i32
	glGetProgramiv(p,0x8B82,&ok)
	if ok == 0 { return "GLES program link failed" }
	glUseProgram(p)
	glGenBuffers(1,&r.vbo)
	glGenBuffers(1,&r.ibo)
	glBindBuffer(ARRAY,r.vbo)
	glBindBuffer(ELEMENT,r.ibo)
	indices:[LIMIT*6]u16
	for i in 0..<LIMIT {
		for offset,j in ([6]u16{0,1,2,0,2,3}) { indices[i*6+j]=u16(i*4)+offset }
	}
	glBufferData(ELEMENT,size_of(indices),&indices,0x88E4)
	glVertexAttribPointer(0,4,0x1406,0,size_of(Vertex),0)
	glVertexAttribPointer(1,4,0x1406,0,size_of(Vertex),offset_of(Vertex,hx))
	glVertexAttribPointer(2,4,BYTE,1,size_of(Vertex),offset_of(Vertex,color))
	for i:u32=0; i<3; i+=1 { glEnableVertexAttribArray(i) }
	glGenTextures(1,&r.texture)
	glBindTexture(TEXTURE,r.texture)
	glTexParameteri(TEXTURE,0x2801,0x2601)
	glTexParameteri(TEXTURE,0x2800,0x2601)
	glTexParameteri(TEXTURE,0x2802,0x812F)
	glTexParameteri(TEXTURE,0x2803,0x812F)
	glPixelStorei(0x0CF5,1)
	glTexImage2D(TEXTURE,0,ALPHA,ATLAS,ATLAS,0,ALPHA,BYTE,nil)
	glEnable(0x0BE2)
	glBlendFunc(0x0302,0x0303)
	if glGetError()!=0 { return "GLES batch setup failed" }
	return ""
}

destroy :: proc(r:^Renderer) {
	glDeleteBuffers(1,&r.vbo)
	glDeleteBuffers(1,&r.ibo)
	glDeleteTextures(1,&r.texture)
	glUseProgram(0)
	glDeleteProgram(r.program)
	r.program,r.vbo,r.ibo,r.texture=0,0,0,0
}

rgba :: proc(c:u32)->[4]u8 { return {u8(c>>24),u8(c>>16),u8(c>>8),u8(c)} }

begin :: proc(r:^Renderer,width,height:i32,color:u32) {
	r.sx,r.sy=f32(width)/1024,f32(height)/600
	r.batches,r.quads=0,0
	glViewport(0,0,width,height)
	glDisable(SCISSOR)
	c:=rgba(color)
	glClearColor(f32(c[0])/255,f32(c[1])/255,f32(c[2])/255,f32(c[3])/255)
	glClear(0x4000)
}

flush :: proc(r:^Renderer) {
	if r.count==0 { return }
	glBufferData(ARRAY,r.count*4*size_of(Vertex),&r.vertices,0x88E0)
	glDrawElements(4,i32(r.count*6),0x1403,nil)
	r.batches+=1
	r.quads+=r.count
	r.count=0
}

clip :: proc(r:^Renderer,x,y,w,h:f32) {
	flush(r)
	glEnable(SCISSOR)
	x0:=i32(math.round(x*r.sx))
	y0:=i32(math.round((600-y-h)*r.sy))
	glScissor(x0,y0,max(0,i32(math.round((x+w)*r.sx))-x0),max(0,i32(math.round((600-y)*r.sy))-y0))
}

unclip :: proc(r:^Renderer) { flush(r); glDisable(SCISSOR) }

quad :: proc(r:^Renderer,x,y,w,h,u,v,s,t,radius:f32,color:u32,border:f32=0) {
	if r.count==LIMIT { flush(r) }
	i:=r.count*4
	r.count+=1
	c:=rgba(color)
	r.vertices[i]={x,y,u,v,w/2,h/2,radius,border,c}
	r.vertices[i+1]={x+w,y,s,v,w/2,h/2,radius,border,c}
	r.vertices[i+2]={x+w,y+h,s,t,w/2,h/2,radius,border,c}
	r.vertices[i+3]={x,y+h,u,t,w/2,h/2,radius,border,c}
	if a := r.rotation; a.active {
		for &p in r.vertices[i:i+4] {
			dx, dy := p.x-a.x, p.y-a.y
			p.x = a.x + a.cosine*dx - a.sine*dy
			p.y = a.y + a.sine*dx + a.cosine*dy
		}
	}
}

rect :: proc(r:^Renderer,x,y,w,h,radius:f32,color:u32,border:f32=0) {
	if w<=0 || h<=0 { return }
	quad(r,x,y,w,h,-w/2,-h/2,w/2,h/2,clamp(radius,0,min(w,h)/2),color,border)
}

glyph :: proc(r:^Renderer,x,y,w,h,u,v:f32,color:u32) {
	quad(r,x,y,w,h,u/ATLAS,v/ATLAS,(u+w)/ATLAS,(v+h)/ATLAS,-1,color)
}

upload :: proc(x,y,w,h:int,pixels:rawptr) {
	glTexSubImage2D(TEXTURE,0,i32(x),i32(y),i32(w),i32(h),ALPHA,BYTE,pixels)
}

end :: proc(r:^Renderer)->string {
	flush(r)
	err:=r.err
	r.err=""
	if glGetError()!=0 { return "GLES frame failed" }
	return err
}

// Rotate subsequent geometry around a logical screen point, including atlas quads.
Rotation :: struct { x, y, sine, cosine: f32, active: bool }

rotate :: proc(r: ^Renderer, x, y, radians: f32) {
	r.rotation = {x, y, math.sin(radians), math.cos(radians), true}
}

line :: proc(r: ^Renderer, x, y, x2, y2, thickness: f32, color: u32) {
	dx, dy := x2-x, y2-y
	length := math.sqrt(dx*dx+dy*dy)
	if length <= 0 { return }
	prev := r.rotation
	defer r.rotation = prev
	r.rotation = {x, y, dy/length, dx/length, true}
	rect(r, x-thickness/2, y-thickness/2, length+thickness, thickness, thickness/2, color)
}
