#define GL_SILENCE_DEPRECATION
#include "MPVBridge.h"
#include <OpenGL/gl3.h>
#include <OpenGL/CGLIOSurface.h>
#include <OpenGL/OpenGL.h>
#include <stdio.h>
#include <dlfcn.h>
#include <stdlib.h>
#include <mpv/client.h>
#include <mpv/render_gl.h>

struct Player {
    mpv_handle *core;
    mpv_render_context *render;
};

static void *load_gl(void *ctx,const char *name) { return dlsym(RTLD_DEFAULT,name); }
const char *player_error(int code) { return mpv_error_string(code); }

void player_destroy(Player *p) {
    if (!p) return;
    if (p->render) {
        mpv_render_context_set_update_callback(p->render,NULL,NULL);
        mpv_render_context_free(p->render);
    }
    if (p->core) mpv_terminate_destroy(p->core);
    free(p);
}

// Requires the same current CGL context for creation, rendering and teardown.
Player *player_create(int software, Update callback, int *status) {
    *status=MPV_ERROR_NOMEM;
    Player *p=calloc(1,sizeof *p);
    if (!p || !(p->core=mpv_create())) goto failed;
    const char *options[][2]={
        {"config","no"},{"load-scripts","no"},{"ytdl","no"},{"autoload-files","no"},
        {"access-references","no"},{"demuxer-lavf-o","protocol_whitelist=file"},
        {"input-default-bindings","no"},{"osc","no"},{"osd-level","0"},{"volume-max","150"},
        {"vo","libmpv"},{"hwdec",software?"no":"videotoolbox,videotoolbox-copy"},
        {"target-trc","srgb"},{"target-prim","bt.709"},{"dither-depth","no"},
        {"hdr-compute-peak","no"},{"keep-open","yes"},{"idle","yes"},{NULL,NULL}
    };
    for(int i=0; options[i][0]; ++i) {
        *status=mpv_set_option_string(p->core,options[i][0],options[i][1]);
        if (*status<0) goto failed;
    }
    if ((*status=mpv_initialize(p->core))<0) goto failed;
    mpv_opengl_init_params gl={.get_proc_address=load_gl};
    mpv_render_param params[]={
        {MPV_RENDER_PARAM_API_TYPE,(void *)MPV_RENDER_API_TYPE_OPENGL},
        {MPV_RENDER_PARAM_OPENGL_INIT_PARAMS,&gl},{0}
    };
    if ((*status=mpv_render_context_create(&p->render,p->core,params))<0) goto failed;
    mpv_render_context_set_update_callback(p->render,callback,NULL);
    return p;
failed:
    player_destroy(p);
    return NULL;
}
int player_open(Player *p,const char *path,int demo,double seconds,int paused) {
    int r=mpv_set_property_string(p->core,"loop-file",demo?"inf":"no");
    if (r<0) return r;
    char options[128];
    snprintf(options,sizeof options,"start=%.6f,pause=%s,aid=auto,sid=auto",seconds,paused?"yes":"no");
    const char *args[]={"loadfile",path,"replace","-1",options,NULL};
    return mpv_command_async(p->core,1,args);
}
int player_pause(Player *p,int paused) {
    const char *args[]={"set","pause",paused?"yes":"no",NULL};
    return mpv_command_async(p->core,2,args);
}
int player_events(Player *p) {
    int error=0;
    for (;;) {
        mpv_event *e=mpv_wait_event(p->core,0);
        if(e->event_id==MPV_EVENT_NONE) return error;
        if(e->event_id==MPV_EVENT_COMMAND_REPLY && e->error<0) error=e->error;
        if(e->event_id==MPV_EVENT_END_FILE) {
            mpv_event_end_file *end=e->data;
            if(end->reason==MPV_END_FILE_REASON_ERROR) error=end->error;
        }
    }
}
char *player_read(Player *p,const char *key) { return mpv_get_property_string(p->core,key); }
void player_release(char *value) { mpv_free(value); }
int player_update(Player *p) { return !!(mpv_render_context_update(p->render)&MPV_RENDER_UPDATE_FRAME); }
int player_set(Player *p,const char *key,const char *value) {
    return mpv_set_property_string(p->core,key,value);
}
int player_seek(Player *p,double seconds) {
    char pos[64];
    snprintf(pos,sizeof pos,"%.6f",seconds);
    const char *args[]={"seek",pos,"absolute+exact",NULL};
    return mpv_command_async(p->core,3,args);
}
int player_resume(Player *p,const char *path,double seconds,int paused,int aid,int sid) {
    char options[256], audio[24]="no", sub[24]="no";
    if (aid>0) snprintf(audio,sizeof audio,"%d",aid);
    if (sid>0) snprintf(sub,sizeof sub,"%d",sid);
    snprintf(options,sizeof options,"start=%.6f,pause=%s,aid=%s,sid=%s",seconds,
             paused?"yes":"no",audio,sub);
    const char *args[]={"loadfile",path,"replace","-1",options,NULL};
    return mpv_command_async(p->core,4,args);
}
void free_target(GLuint fbo, GLuint tex) {
    glDeleteFramebuffers(1,&fbo);
    glDeleteTextures(1,&tex);
}
// Share a 16-bit float framebuffer with Metal. No CPU readback for normal playback.
GLuint video_target(void *surface,int w,int h,GLuint *tex) {
    GLuint fbo=0;
    glGenTextures(1,tex);
    glBindTexture(GL_TEXTURE_RECTANGLE,*tex);
    glTexParameteri(GL_TEXTURE_RECTANGLE, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    CGLError status=CGLTexImageIOSurface2D(CGLGetCurrentContext(),GL_TEXTURE_RECTANGLE,
                        GL_RGBA16F,w,h,GL_RGBA,GL_HALF_FLOAT,(IOSurfaceRef)surface,0);
    if (status==kCGLNoError) {
        glGenFramebuffers(1,&fbo);
        glBindFramebuffer(GL_FRAMEBUFFER,fbo);
        glFramebufferTexture2D(GL_FRAMEBUFFER,GL_COLOR_ATTACHMENT0,GL_TEXTURE_RECTANGLE,*tex,0);
        if (glCheckFramebufferStatus(GL_FRAMEBUFFER)==GL_FRAMEBUFFER_COMPLETE) {
            glBindFramebuffer(GL_FRAMEBUFFER,0);
            glBindTexture(GL_TEXTURE_RECTANGLE,0);
            return fbo;
        }
    }
    free_target(fbo,*tex);
    return 0;
}
int player_draw(Player *p,GLuint fbo,int w,int h) {
    mpv_opengl_fbo target={(int)fbo,w,h,GL_RGBA16F};
    int block=0,depth=16;
    mpv_render_param params[]={{MPV_RENDER_PARAM_OPENGL_FBO,&target},
        {MPV_RENDER_PARAM_DEPTH,&depth},{MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME,&block},{0}};
    int status=mpv_render_context_render(p->render,params);
    glFinish(); // Make all GL writes visible before using the IOSurface from Metal.
    return status;
}
