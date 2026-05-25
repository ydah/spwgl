/* SPDX-License-Identifier: MIT */

#ifndef SPWGL_AUDIO_H
#define SPWGL_AUDIO_H

extern int sap_audio_load(const char *path);
extern void sap_audio_play(int id, int loop, float volume);

#endif
