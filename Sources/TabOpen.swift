/// How a tab added through `/tab` shows: in front unless `background`, with the keyboard only on `focus`.
struct TabOpen {
  let selects: Bool
  let takesKeyboard: Bool

  init(input: [String: Any], paneHasTabs: Bool) {
    let background = input["background"] as? Bool == true
    selects = !background || !paneHasTabs
    takesKeyboard = !background && input["focus"] as? Bool == true
  }
}
