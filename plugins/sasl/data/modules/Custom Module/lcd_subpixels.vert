#version 330 core
layout(location = 0) in vec2 a_pos;
void main() {
    gl_Position = vec4(a_pos / vec2(1536.0, 1136.0) - 1.0, 0.0, 1.0);
}
