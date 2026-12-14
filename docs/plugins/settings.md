# Plugin settings

A plugin **declares** what can be set; the app **draws** it in the Settings tab named by the
plugin's `section`, under the plugin's name, while the plugin is on. The plugin reads the
values with `stored`. Nothing about a plugin goes into `AppSettings`.

## Declaring

```swift
var settings: [PluginSetting] {
    [PluginSetting(key: "word", title: "Chapter word:", kind: .text(default: "Chapter", prompt: "Chapter")),
     PluginSetting(key: "start", title: "First number:", kind: .number(range: 0...999, step: 1, default: 1, unit: "")),
     PluginSetting(key: "pad", title: "Pad numbers with zeros", help: "Chapter 01 instead of Chapter 1",
                   kind: .toggle(default: false))]
}
```

| Kind | Drawn as | Read with |
|---|---|---|
| `.toggle(default:)` | a switch | `stored.bool(key)` |
| `.choice(options:default:)` | a menu; options are `(value, label)` | `stored.string(key)` |
| `.number(range:step:default:unit:)` | a stepper | `stored.number(key)` |
| `.text(default:prompt:)` | a text field | `stored.string(key)` |
| `.custom` | a view the app supplies (lists, editors) | `stored.decoded(T.self, key)` |

`help` becomes the control's tooltip.

## Where they appear

| `section` | Tab | Drawn |
|---|---|---|
| `.general` | General | a form section per plugin |
| `.output` | Output | a form section per plugin |
| `.services` | Services | a block per service, added with Add Service |
| `.bookInfo` | Metadata | the catalogues first, each with its switch |
| `.cds` | CDs | a block per plugin, under the CD settings |

A plugin without settings still has its switch in its tab. Some features also list their
plugins where it makes sense: Output has a switch per `OutputTarget` where made audiobooks go,
Metadata → Take each detail from offers each catalogue that `offers` the detail, Fetch
Metadata's catalogue menu chooses which ones a search asks, and CDs → Read discs with appears
when more than one `DiscReader` is on.

## Storing

Values are in the user's preferences (`UserDefaults`) as `plugin.<id>.<key>`. A setting that
existed before it was a plugin setting names its old key with `storageKey:`, so nothing set
before is lost:

```swift
PluginSetting(key: "services", title: "Lookup services", kind: .custom, storageKey: "discServices")
```

A plugin may write its own values too (`stored.set(true, "pad")`,
`stored.set(encoded: list, "services")`).

## Custom settings

For anything the five kinds can't draw, declare `.custom` and add a view for it to
`CustomPluginSettings` in `Sources/SonusLibri/Views/PluginSettingsViews.swift`, matched by
plugin id and key. The view reads and writes the value through the plugin (`DiscServicesEditor`
is the example: the Disc Databases plugin's list of lookup services). Custom views are part of
the Mac front end; a port draws its own.
