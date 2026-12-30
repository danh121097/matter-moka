# Licences

Matter Moka itself is under the [MIT licence](../../LICENSE). It contains work of others, and this folder is part of the app too (`Contents/Resources/Licenses`).

| What | Whose | Licence |
| --- | --- | --- |
| The six crates other than `chat-bridge`: network, sync, storage, rules, Markdown, notifications. Renamed and cut down | Copyright (c) 2026 Aryakumar Jha | MIT, [core-MIT.txt](core-MIT.txt) |
| `chat-model/src/emoji.tsv`, the emoji list of the [Mattermost](https://github.com/mattermost/mattermost) web app, rewritten | Copyright (c) 2015-present Mattermost, Inc. | Apache 2.0, [Apache-2.0.txt](Apache-2.0.txt) |
| [emoji-datasource](https://github.com/iamcal/emoji-data), which that list comes from | Copyright (c) 2013 Cal Henderson | MIT, [emoji-datasource-MIT.txt](emoji-datasource-MIT.txt) |
| `chat-markdown/fixtures/webapp.json`, test cases of the Mattermost web app, rewritten. Not in the app | Copyright (c) 2015-present Mattermost, Inc. | Apache 2.0, [Apache-2.0.txt](Apache-2.0.txt) |
| The Rust libraries that are compiled in | Each its own | [libraries.txt](libraries.txt), written by `scripts/licences.py` |

Where the core crates come from is in [architecture](../../docs/architecture.md#where-the-core-comes-from).
