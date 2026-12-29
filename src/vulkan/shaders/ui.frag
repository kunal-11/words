#version 450

layout(location = 0) in vec2 in_pos;
layout(location = 1) flat in vec2 in_half_dims;
layout(location = 2) flat in vec4 in_tint;
layout(location = 3) flat in vec4 in_radius;
layout(location = 4) flat in float in_border_width;
layout(location = 5) flat in vec4 in_border_color;

layout(location = 0) out vec4 out_color;

void main() {
    vec2 q = abs(in_pos) - in_half_dims;
    float d = length(max(q, 0)) + min(max(q.x, q.y), 0);

    float border_t = clamp(d + in_border_width + 0.5, 0, 1);
    float shape = clamp(0.5 - d, 0, 1);

    vec4 color = mix(in_tint, in_border_color, border_t) * shape;
    out_color = color;
}
