import assert from "node:assert/strict";
import { test } from "node:test";
import { marketingDeviceModel } from "../src/device-model.js";

test("marketingDeviceModel formats known iPhone and iPad identifiers", () => {
  assert.equal(marketingDeviceModel("iPhone17,1"), "iPhone 16 Pro (iPhone17,1)");
  assert.equal(marketingDeviceModel("iPhone17,2"), "iPhone 16 Pro Max (iPhone17,2)");
  assert.equal(marketingDeviceModel("iPhone19,3"), "iPhone 18 Pro Max (iPhone19,3)");
  assert.equal(marketingDeviceModel("iPhone19,7"), "iPhone 18 Pro Max (iPhone19,7)");
  assert.equal(marketingDeviceModel("iPad16,3"), "iPad Pro 11-inch (M4) (iPad16,3)");
});

test("marketingDeviceModel leaves unknown identifiers unchanged", () => {
  assert.equal(marketingDeviceModel("iPhone99,1"), "iPhone99,1");
  assert.equal(marketingDeviceModel("arm64"), "arm64");
  assert.equal(marketingDeviceModel(""), "");
});
