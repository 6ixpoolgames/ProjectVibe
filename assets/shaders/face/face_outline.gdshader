// Written by Claude (claude-fable-5-2), 2026-12-04. History: assets/scripts/face/CHANGELOG.md.
// The head's outline: the mesh drawn again, pushed out along its normals and showing only its inside (an inverted
// hull), the same way the body and clothes are outlined. Vertex colour blue thins it where a full line is too much.
shader_type spatial;
render_mode unshaded, cull_front;

uniform vec3 colour : source_color = vec3(0.165, 0.078, 0.078);
uniform float width = 0.0013; // metres

void vertex() {
	VERTEX += NORMAL * width * COLOR.b;
}

void fragment() {
	ALBEDO = colour;
}
