#pragma once
#include <stdint.h>
typedef struct Player Player;
typedef void (*Update)(void *);
Player *player_create(int software, Update callback, int *status);
void player_destroy(Player *);
int player_open(Player *,const char *path,int demo,double seconds,int paused);
int player_pause(Player *,int paused);
const char *player_error(int code);
int player_events(Player *);
char *player_read(Player *,const char *property);
void player_release(char *);
int player_update(Player *);
int player_set(Player *,const char *key,const char *value);
int player_resume(Player *,const char *path,double seconds,int paused,int aid,int sid);
int player_seek(Player *,double seconds);
int player_draw(Player *,unsigned int fbo,int width,int height);
unsigned int video_target(void *surface,int w,int h,unsigned int *tex);
void free_target(unsigned int fbo,unsigned int tex);
