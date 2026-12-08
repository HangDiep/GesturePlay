// Small, infrequent edge-contrast sample. This is not recognition confidence.
export function imageQuality({ data, width, height }) {
  if (width < 3 || height < 3 || data.length < width * height * 4) return null;
  const gray = new Float32Array(width * height);
  let brightness = 0;
  for (let i = 0; i < gray.length; i++) {
    gray[i] = data[i * 4] * .299 + data[i * 4 + 1] * .587 + data[i * 4 + 2] * .114;
    brightness += gray[i];
  }
  let sum = 0, squares = 0, count = 0;
  for (let y = 1; y < height - 1; y++) for (let x = 1; x < width - 1; x++) {
    const i = y * width + x;
    const edge = gray[i - 1] + gray[i + 1] + gray[i - width] + gray[i + width] - 4 * gray[i];
    sum += edge; squares += edge * edge; count++;
  }
  return { sharpness_score: Math.max(0, squares / count - (sum / count) ** 2), brightness: brightness / gray.length };
}
export function percentile(values, fraction) {
  if (!values.length) return null;
  const sorted = [...values].sort((a, b) => a - b);
  return sorted[Math.ceil(fraction * sorted.length) - 1];
}
