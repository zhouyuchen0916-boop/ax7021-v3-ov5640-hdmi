#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include "tiny_face_preprocess.h"
static uint32_t random_state=0x1340a89U;
static uint32_t random32(void){random_state^=random_state<<13;random_state^=random_state>>17;random_state^=random_state<<5;return random_state;}
static void reference(const uint8_t *f,uint32_t stride,uint8_t *o){
 for(uint32_t y=0;y<120;y++)for(uint32_t x=0;x<160;x++){
  uint32_t sum=0;
  for(uint32_t dy=0;dy<6;dy++)for(uint32_t dx=0;dx<8;dx++){
   const uint8_t *p=f+(y*6+dy)*stride+(x*8+dx)*3;
   sum+=(29U*p[0]+150U*p[1]+77U*p[2]+128U)>>8;
  }
  o[y*160+x]=(uint8_t)((sum+24)/48);
 }
}
int main(void){
 uint8_t *frame=(uint8_t*)malloc(3872U*720U),a[19200],b[19200];
 if(!frame)return 2;
 for(int test=0;test<48;test++){
  uint32_t stride=(test&1)?3872U:3840U;
  for(uint32_t i=0;i<stride*720;i++)frame[i]=test==0?0:test==1?255:test==2?(uint8_t)i:test==3?(uint8_t)(i/stride):(uint8_t)random32();
  reference(frame,stride,a);tiny_face_preprocess_720p(frame,stride,b);
  for(int i=0;i<19200;i++)if(a[i]!=b[i]){printf("FAIL test=%d index=%d ref=%d fast=%d\n",test,i,a[i],b[i]);free(frame);return 1;}
 }
 free(frame);puts("PREPROCESS_CASES=48 PIXELS_COMPARED=921600 MISMATCHES=0");return 0;
}
