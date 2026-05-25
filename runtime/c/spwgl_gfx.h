/* SPDX-License-Identifier: MIT */

#ifndef SPWGL_GFX_H
#define SPWGL_GFX_H

extern void sap_begin_frame(float r, float g, float b, float a);
extern void sap_end_frame(void);
extern void sap_draw_rect(float x, float y, float w, float h, float r, float g, float b, float a);
extern int sap_create_mesh(const float *vertices, int v_size, const int *indices, int i_count);
extern int sap_create_material(int vs_id, int fs_id);
extern void sap_set_uniform_f32(int mat_id, int loc, float v);
extern void sap_set_uniform_vec3(int mat_id, int loc, float x, float y, float z);
extern void sap_set_uniform_mat4(int mat_id, int loc, const float *m16);
extern void sap_draw_mesh(int mesh_id, int material_id);

#endif
