#version 450

layout(location = 0) in vec2 in_p;
layout(location = 1) in vec2 in_half_dims;
layout(location = 2) in vec4 in_tint;
layout(location = 3) in vec4 radius;
layout(location = 4) in float border_width;
layout(location = 5) in vec4 border_color;

layout(location = 0) out vec2 out_pos;
layout(location = 1) flat out vec2 out_half_dims;
layout(location = 2) flat out vec4 out_tint;
layout(location = 3) flat out vec4 out_radius;
layout(location = 4) flat out float out_border_width;
layout(location = 5) flat out vec4 out_border_color;

layout(push_constant, std430) uniform PushConstants {
    vec2 ndc_scale;
} pc;

const vec2 vertex[4] = vec2[](
        vec2(-1, -1),
        vec2(1, -1),
        vec2(-1, 1),
        vec2(1, 1));

const vec2 extend = vec2(0.5, 0.5);

void main() {
    vec2 vertex_p = vertex[gl_VertexIndex];
    vec2 pos = (in_half_dims + extend) * vertex_p;
    vec2 screen_p = in_p + pos;
    vec2 ndc_p = screen_p * pc.ndc_scale + vec2(-1, -1);
    gl_Position = vec4(ndc_p, 0, 1);

    out_pos = pos;
    out_half_dims = in_half_dims;
    out_tint = in_tint;
    out_radius = radius;
    out_border_width = border_width;
    out_border_color = border_color;
}
