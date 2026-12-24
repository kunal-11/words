#version 450

layout(location = 0) flat in vec4 in_tint;
layout(location = 0) out vec4 out_color;

void main() {
    vec4 sampled = vec4(1, 1, 1, 1); // texture(sprites, vec3(in_uv, float(in_texture_id)));
    vec4 color = sampled * in_tint;
    if (color.w == 0) discard;
    out_color = color;
}
