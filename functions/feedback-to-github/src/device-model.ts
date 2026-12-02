/**
 * Maps a hardware identifier (`uname` machine, such as iPhone17,1) to a
 * marketing name for the GitHub issue. Unknown identifiers are left unchanged.
 * Wi-Fi and Cellular variants share one name.
 */
const DEVICE_MARKETING_NAMES: Record<string, string> = {
  // iPhone 12
  "iPhone13,1": "iPhone 12 mini",
  "iPhone13,2": "iPhone 12",
  "iPhone13,3": "iPhone 12 Pro",
  "iPhone13,4": "iPhone 12 Pro Max",
  // iPhone 13 and SE (3rd generation)
  "iPhone14,2": "iPhone 13 Pro",
  "iPhone14,3": "iPhone 13 Pro Max",
  "iPhone14,4": "iPhone 13 mini",
  "iPhone14,5": "iPhone 13",
  "iPhone14,6": "iPhone SE (3rd generation)",
  // iPhone 14
  "iPhone14,7": "iPhone 14",
  "iPhone14,8": "iPhone 14 Plus",
  "iPhone15,2": "iPhone 14 Pro",
  "iPhone15,3": "iPhone 14 Pro Max",
  // iPhone 15
  "iPhone15,4": "iPhone 15",
  "iPhone15,5": "iPhone 15 Plus",
  "iPhone16,1": "iPhone 15 Pro",
  "iPhone16,2": "iPhone 15 Pro Max",
  // iPhone 16
  "iPhone17,1": "iPhone 16 Pro",
  "iPhone17,2": "iPhone 16 Pro Max",
  "iPhone17,3": "iPhone 16",
  "iPhone17,4": "iPhone 16 Plus",
  "iPhone17,5": "iPhone 16e",
  // iPhone 17 and iPhone Air
  "iPhone18,1": "iPhone 17 Pro",
  "iPhone18,2": "iPhone 17 Pro Max",
  "iPhone18,3": "iPhone 17",
  "iPhone18,4": "iPhone Air",
  "iPhone18,5": "iPhone 17e",
  // iPhone 18 (US Pro Max is iPhone19,3; other regions are iPhone19,7)
  "iPhone19,2": "iPhone 18 Pro",
  "iPhone19,3": "iPhone 18 Pro Max",
  "iPhone19,4": "iPhone Duo",
  "iPhone19,7": "iPhone 18 Pro Max",

  // iPad (10th generation) and iPad (A16)
  "iPad13,18": "iPad (10th generation)",
  "iPad13,19": "iPad (10th generation)",
  "iPad15,7": "iPad (A16)",
  "iPad15,8": "iPad (A16)",
  // iPad Air
  "iPad13,16": "iPad Air (5th generation)",
  "iPad13,17": "iPad Air (5th generation)",
  "iPad14,8": "iPad Air 11-inch (M2)",
  "iPad14,9": "iPad Air 11-inch (M2)",
  "iPad14,10": "iPad Air 13-inch (M2)",
  "iPad14,11": "iPad Air 13-inch (M2)",
  "iPad15,3": "iPad Air 11-inch (M3)",
  "iPad15,4": "iPad Air 11-inch (M3)",
  "iPad15,5": "iPad Air 13-inch (M3)",
  "iPad15,6": "iPad Air 13-inch (M3)",
  "iPad16,8": "iPad Air 11-inch (M4)",
  "iPad16,9": "iPad Air 11-inch (M4)",
  "iPad16,10": "iPad Air 13-inch (M4)",
  "iPad16,11": "iPad Air 13-inch (M4)",
  // iPad mini
  "iPad14,1": "iPad mini (6th generation)",
  "iPad14,2": "iPad mini (6th generation)",
  "iPad16,1": "iPad mini (A17 Pro)",
  "iPad16,2": "iPad mini (A17 Pro)",
  "iPad19,1": "iPad mini (A20 Pro)",
  "iPad19,2": "iPad mini (A20 Pro)",
  // iPad Pro
  "iPad14,3": "iPad Pro 11-inch (M2)",
  "iPad14,4": "iPad Pro 11-inch (M2)",
  "iPad14,5": "iPad Pro 12.9-inch (M2)",
  "iPad14,6": "iPad Pro 12.9-inch (M2)",
  "iPad16,3": "iPad Pro 11-inch (M4)",
  "iPad16,4": "iPad Pro 11-inch (M4)",
  "iPad16,5": "iPad Pro 13-inch (M4)",
  "iPad16,6": "iPad Pro 13-inch (M4)",
  "iPad17,1": "iPad Pro 11-inch (M5)",
  "iPad17,2": "iPad Pro 11-inch (M5)",
  "iPad17,3": "iPad Pro 13-inch (M5)",
  "iPad17,4": "iPad Pro 13-inch (M5)",
};

/** "iPhone 16 Pro (iPhone17,1)", or the raw id when the table has no name. */
export function marketingDeviceModel(model: string): string {
  const name = DEVICE_MARKETING_NAMES[model];
  return name ? `${name} (${model})` : model;
}
