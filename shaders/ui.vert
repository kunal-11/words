#version 450

layout(location = 0) in vec2 in_p;
layout(location = 1) in vec2 in_dims;
layout(location = 2) in vec4 in_tint;

layout(location = 0) flat out vec4 out_tint;

const vec2 vertex[4] = vec2[](
        vec2(0, 0),
        vec2(1, 0),
        vec2(0, 1),
        vec2(1, 1));

layout(push_constant, std430) uniform PushConstants {
    vec2 ndc_scale;
} pc;

void main() {
    vec2 vertex_p = vertex[gl_VertexIndex];
    vec2 screen_p = in_p + in_dims * vertex_p;
    vec2 ndc_p = screen_p * pc.ndc_scale + vec2(-1, -1);

    gl_Position = vec4(ndc_p, 0, 1);
    out_tint = in_tint;
}
