// SPDX-License-Identifier: MPL-2.0
// A tiny original guest exercising real UIKit / EAGL / RemoteIO.
#include "system_headers.h"
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#ifndef GUEST_ES
#define GUEST_ES 1
#endif
@interface CAEAGLLayer : CALayer
- (void)setOpaque:(bool)opaque;
@end
@interface EAGLContext : NSObject
- (id)initWithAPI:(unsigned int)api;
+ (bool)setCurrentContext:(EAGLContext *)context;
- (bool)renderbufferStorage:(unsigned int)target fromDrawable:(id)drawable;
- (bool)presentRenderbuffer:(unsigned int)target;
@end
@interface UIScreen (FixtureBounds)
- (CGRect)bounds;
@end
// Use the OES functions exposed by the iPhone OS 3.0 SDK. The HLE
// exports both the GLES1 functions and aliases for programmable contexts.
typedef unsigned int GLuint;
typedef unsigned int GLenum;
typedef int GLsizei;
typedef int GLint;
extern void glGenFramebuffersOES(GLsizei,GLuint*);
extern void glGenRenderbuffersOES(GLsizei,GLuint*);
extern void glBindFramebufferOES(GLenum,GLuint);
extern void glBindRenderbufferOES(GLenum,GLuint);
extern void glFramebufferRenderbufferOES(GLenum,GLenum,GLenum,GLuint);
extern GLenum glCheckFramebufferStatusOES(GLenum);
extern void glGetRenderbufferParameterivOES(GLenum,GLenum,GLint*);
extern GLenum glGetError(void);
extern void glViewport(GLint,GLint,GLsizei,GLsizei);
extern void glClearColor(float,float,float,float);
extern void glClear(GLenum);
extern void glEnable(GLenum);
extern void glDisable(GLenum);
extern void glScissor(GLint,GLint,GLsizei,GLsizei);
#define FRAMEBUFFER 0x8d40
#define RENDERBUFFER 0x8d41
#define COLOR_ATTACHMENT0 0x8ce0
#define RENDERBUFFER_WIDTH 0x8d42
#define RENDERBUFFER_HEIGHT 0x8d43
#define FRAMEBUFFER_COMPLETE 0x8cd5
#define COLOR_BUFFER_BIT 0x4000
#define SCISSOR_TEST 0x0c11

typedef void *AudioComponent;
typedef void *AudioUnit;
typedef int32_t OSStatus;
typedef struct { uint32_t type, subtype, manufacturer, flags, mask; } ComponentDescription;
typedef struct { double rate; uint32_t format, flags, bytesPerPacket, framesPerPacket, bytesPerFrame, channels, bits, reserved; } StreamFormat;
typedef struct { uint32_t channels, size; void *data; } Buffer;
typedef struct { uint32_t count; Buffer buffers[1]; } BufferList;
typedef OSStatus (*RenderCallback)(void*,uint32_t*,const void*,uint32_t,uint32_t,BufferList*);
typedef struct { RenderCallback callback; void *refcon; } Callback;
extern AudioComponent AudioComponentFindNext(AudioComponent,const ComponentDescription*);
extern OSStatus AudioComponentInstanceNew(AudioComponent,AudioUnit*);
extern OSStatus AudioUnitSetProperty(AudioUnit,uint32_t,uint32_t,uint32_t,const void*,uint32_t);
extern OSStatus AudioUnitInitialize(AudioUnit);
extern OSStatus AudioOutputUnitStart(AudioUnit);
static unsigned audio_count=0;
static OSStatus fill_audio(void *ref,uint32_t *flags,const void *stamp,uint32_t bus,uint32_t frames,BufferList *list) {
    static unsigned phase=0;
    for(unsigned n=0;n<list->count;n++) {
        Buffer *b=&list->buffers[n];int16_t *pcm=b->data;
        for(unsigned i=0;pcm && i<b->size/2;i++) { pcm[i]=(phase++%100)<50?1000:-1000; }
    }
    if(++audio_count==1 || audio_count==32) { printf("[SELFTEST] audio callbacks=%u frames=%u\n",audio_count,frames); fflush(stdout); }
    return 0;
}
static AudioUnit unit;
static void start_audio(void) {
    ComponentDescription d={0x61756f75,0x72696f63,0x6170706c,0,0};
    AudioComponent c=AudioComponentFindNext(0,&d);
    if(!c){ printf("[SELFTEST] AudioComponentFindNext failed\n"); fflush(stdout);return; }
    OSStatus a=AudioComponentInstanceNew(c,&unit);
    // Reproduce the user's reported unspecified sample rate (0 Hz).
    StreamFormat f={0.0,0x6c70636d,12,4,1,4,2,16,0};
    Callback cb={fill_audio,0};
    OSStatus b=AudioUnitSetProperty(unit,8,1,0,&f,sizeof(f));
    OSStatus e=AudioUnitSetProperty(unit,23,1,0,&cb,sizeof(cb));
    OSStatus g=AudioUnitInitialize(unit), h=AudioOutputUnitStart(unit);
    printf("[SELFTEST] audio setup=%d,%d,%d,%d,%d\n",a,b,e,g,h);fflush(stdout);
}
@interface FixtureView : UIView
@end
@implementation FixtureView
+ (Class)layerClass { return [CAEAGLLayer class]; }
@end
@interface FixtureDelegate : NSObject
- (void)applicationDidFinishLaunching:(id)application;
- (void)tick:(NSTimer*)timer;
@end
static UIWindow *win;
static FixtureView *view;
static EAGLContext *context;
static GLuint fb,rb;
static GLint width,height;
static unsigned frames;
@implementation FixtureDelegate
- (void)applicationDidFinishLaunching:(id)application {
    printf("[SELFTEST] guest began GLES%d\n",GUEST_ES);fflush(stdout);
    CGRect b=[[UIScreen mainScreen] bounds];
    win=[[UIWindow alloc] initWithFrame:b];
    view=[[FixtureView alloc] initWithFrame:[win bounds]];
    [win addSubview:view];[win makeKeyAndVisible];
    [(CAEAGLLayer*)[view layer] setOpaque:true];
    context=[[EAGLContext alloc] initWithAPI:GUEST_ES];
    if(!context || ![EAGLContext setCurrentContext:context]){
        printf("[SELFTEST] EAGL context creation failed\n");fflush(stdout);return;
    }
    glGenFramebuffersOES(1,&fb);glGenRenderbuffersOES(1,&rb);
    glBindFramebufferOES(FRAMEBUFFER,fb);glBindRenderbufferOES(RENDERBUFFER,rb);
    if(![context renderbufferStorage:RENDERBUFFER fromDrawable:[view layer]]){
        printf("[SELFTEST] drawable storage failed\n");fflush(stdout);return;
    }
    glFramebufferRenderbufferOES(FRAMEBUFFER,COLOR_ATTACHMENT0,RENDERBUFFER,rb);
    glGetRenderbufferParameterivOES(RENDERBUFFER,RENDERBUFFER_WIDTH,&width);
    glGetRenderbufferParameterivOES(RENDERBUFFER,RENDERBUFFER_HEIGHT,&height);
    GLenum status=glCheckFramebufferStatusOES(FRAMEBUFFER);
    printf("[SELFTEST] FBO status=0x%x size=%dx%d err=0x%x\n",status,width,height,glGetError());fflush(stdout);
    if(status!=FRAMEBUFFER_COMPLETE || width<1 || height<1)return;
    [NSTimer scheduledTimerWithTimeInterval:1.0/15.0 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
    [self tick:nil];
    start_audio();
}
- (void)tick:(NSTimer*)timer {
    [EAGLContext setCurrentContext:context];
    glBindFramebufferOES(FRAMEBUFFER,fb);
    glViewport(0,0,width,height);
    glDisable(SCISSOR_TEST);
    glClearColor(1.0,0.0,0.0,1.0);glClear(COLOR_BUFFER_BIT);
    glEnable(SCISSOR_TEST);
    glScissor(width/2,0,width-width/2,height/2);
    glClearColor(0.0,1.0,0.0,1.0);glClear(COLOR_BUFFER_BIT);
    glScissor(0,height/2,width/2,height-height/2);
    glClearColor(0.0,0.0,1.0,1.0);glClear(COLOR_BUFFER_BIT);
    glScissor(width/2,height/2,width-width/2,height-height/2);
    glClearColor(1.0,1.0,0.0,1.0);glClear(COLOR_BUFFER_BIT);
    glDisable(SCISSOR_TEST);
    glBindRenderbufferOES(RENDERBUFFER,rb);
    bool ok=[context presentRenderbuffer:RENDERBUFFER];
    if(++frames==1||frames==30||frames==120) {
        printf("[SELFTEST] frame=%u presented=%d gl_error=0x%x\n",frames,ok,glGetError());fflush(stdout);
    }
}
@end
int main(int argc,char **argv) {
    NSAutoreleasePool *pool=[NSAutoreleasePool new];
    char name[]="Fixture";char *args[]={name,0};
    int r=UIApplicationMain(1,args,0,NSStringFromClass([FixtureDelegate class]));
    [pool drain];return r;
}
