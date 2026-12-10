package se.nomar.alma

/** Colour scheme of the chat page. [System] follows the device. */
public enum class AlmaTheme(internal val wireValue: String) {
    Light("light"),
    Dark("dark"),
    System("system"),
}
