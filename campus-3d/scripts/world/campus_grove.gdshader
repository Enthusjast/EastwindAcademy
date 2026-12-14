shader_type spatial;
render_mode unshaded;

// Blender stores one colour per cell in linear space. Preserve flat light
// planes and the square silhouette at all three levels of detail.
varying vec3 paint;
void vertex(){
    vec3 n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
    float sun = dot(n,normalize(vec3(.48,.82,.28)));
    float variety = sin(dot(MODEL_MATRIX[3].xz, vec2(4.32,7.66)));
    vec3 leaf = COLOR.rgb * (vec3(1.) + vec3(.089,.032,-.084)*variety);
    vec3 shade = mix(vec3(.48,.57,.73),vec3(1.16,1.10,.99),clamp(.36+sun*.83,0.,1.));
    paint = leaf * shade;
}
void fragment(){
    ALBEDO = OUTPUT_IS_SRGB ? max(vec3(0.),1.055*pow(paint,vec3(1./2.4))-.055) : paint;
}
