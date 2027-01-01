#version 460 core
#include <flutter/runtime_effect.glsl>

precision highp float;

// La interfaz de NeoFy se enrolla en un disco, gira hasta convertirse en los
// surcos de un vinilo y se cuela por el agujero del centro.
//
// Todo va en unidades de diseno: la ventana mide 720 de alto.
uniform vec2 uMitad;    // media ventana
uniform float uEscala;  // pixeles por unidad
uniform float uDisco;   // 0 rectangulo, 1 disco
uniform float uTirar;   // cuanto se ha colado
uniform float uGiro;
uniform float uBarrido; // arco que mezcla cada surco
uniform float uHueco;   // radio del agujero
uniform float uLuz;     // deshace el velo de Ajustes
uniform float uRadio;   // radio del disco
uniform float uAro;
uniform vec4 uHoja;     // panel de Ajustes: centro y semitamano
uniform vec3 uFondo;
uniform sampler2D uFoto;

out vec4 salida;

const int kTomas = 40;

vec4 toma(float radio, float angulo) {
  float cs = cos(angulo);
  float sn = sin(angulo);
  float borde = min(uMitad.x / max(abs(cs), 1e-4), uMitad.y / max(abs(sn), 1e-4));
  vec2 s = radio * mix(1.0, borde / uRadio, uDisco) * vec2(cs, sn);
  vec2 dentro = smoothstep(vec2(-1.0), vec2(1.5), s + uMitad) *
                smoothstep(vec2(-1.0), vec2(1.5), uMitad - s);
  vec3 c = texture(uFoto, (s + uMitad) / (2.0 * uMitad)).rgb;
  vec2 k = abs(s - uHoja.xy);
  if (k.x > uHoja.z || k.y > uHoja.w) {
    c = min(c * uLuz, vec3(1.0));
  }
  return vec4(c, dentro.x * dentro.y);
}

void main() {
  vec2 d = FlutterFragCoord().xy / uEscala - uMitad;
  float r = max(length(d), 0.5);
  float th = atan(d.y, d.x);
  float limite = mix(length(uMitad) + 6.0, uRadio, uDisco);
  float rr = sqrt(r * r + uTirar * (1.0 + 0.05 * uTirar) * limite * limite);
  float ths = th - uGiro * (1.0 + 90.0 / (rr + 90.0)) - 0.9 * log(rr / r);

  vec3 media = vec3(0.0);
  vec3 viva = vec3(0.0);
  float pesos = 1e-4;
  float dentro = 0.0;
  if (uBarrido < 0.01) {
    vec4 c = toma(rr, ths);
    media = c.rgb * c.a;
    viva = media;
    dentro = c.a;
  } else {
    float lleno = smoothstep(4.4, 6.2, uBarrido);
    float grano = 0.2 + 0.6 * fract(sin(dot(d, vec2(12.9898, 78.233))) * 43758.5453);
    for (int i = 0; i < kTomas; i++) {
      float f = (float(i) + grano) / float(kTomas);
      vec4 c = toma(rr, ths + uBarrido * f);
      float lum = dot(c.rgb, vec3(0.3, 0.59, 0.11));
      float sat = max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b));
      float w = (0.012 + lum * lum * 0.12 + sat * sat * 2.4) *
                mix(0.02 + sin(3.14159 * f), 1.0, lleno);
      media += c.rgb * c.a;
      viva += c.rgb * c.a * w;
      pesos += w;
      dentro += c.a;
    }
    media /= float(kTomas);
    viva /= pesos;
    dentro /= float(kTomas);
  }

  float surcos = smoothstep(0.0, 2.6, uBarrido);
  float cubre = mix(dentro, smoothstep(0.0, 0.06, dentro), surcos * 0.9);
  vec3 col = mix(media / max(dentro, 0.001), viva * 1.05, surcos * 0.9);
  float fino = 0.5 + 0.5 * sin(rr * 2.1);
  float ancho = fract(sin(floor(rr / 6.0) * 91.7) * 4375.5);
  col *= mix(1.0, 0.62 + 0.30 * fino + 0.22 * ancho, surcos);
  float brillo = pow(abs(cos(th - 0.75)), 26.0) + 0.6 * pow(abs(cos(th - 0.35)), 60.0);
  col += surcos * dentro * brillo * vec3(0.20, 0.19, 0.22) * (0.6 + 0.4 * fino);
  if (uHueco > 1.0) {
    col *= smoothstep(uHueco * 0.98, uHueco + 34.0, r);
  }
  col = mix(uFondo, col, cubre);

  if (uHueco > 1.0) {
    vec3 luzAro = mix(vec3(0.95, 0.93, 0.9), viva * 1.5 + 0.22, 0.75 * dentro);
    float linea = 1.0 - smoothstep(0.4, 2.1, abs(r - uHueco));
    float halo = exp(-max(r - uHueco, 0.0) / 9.0) * step(uHueco, r);
    col = mix(col, vec3(0.0), 1.0 - smoothstep(uHueco - 0.7, uHueco + 0.7, r));
    col += uAro * luzAro * (linea * 0.9 + halo * 0.34);
  }
  salida = vec4(col, 1.0);
}
