import test from 'node:test';
import assert from 'node:assert/strict';
import { imageQuality, percentile } from '../../flutter_app/web/vision/image_quality.mjs';

test('sharpness distinguishes edge contrast and reports brightness, not confidence', () => {
  const data = new Uint8ClampedArray(8 * 8 * 4).fill(128);
  assert.equal(imageQuality({ data, width:8, height:8 }).sharpness_score, 0);
  assert(Math.abs(imageQuality({ data, width:8, height:8 }).brightness - 128) < .01);
  for (let y = 0; y < 8; y++) for (let x = 0; x < 8; x++) {
    const value = (x + y) % 2 ? 255 : 0;
    data.set([value,value,value,255], (y * 8 + x) * 4);
  }
  assert(imageQuality({ data, width:8, height:8 }).sharpness_score > 1000);
});
test('p95 is computed from the observed sample window without mutating it', () => {
  const values = Array.from({length:100}, (_, i) => 100 - i);
  assert.equal(percentile(values, .95), 95);
  assert.equal(values[0], 100);
  assert.equal(percentile([], .95), null);
});
