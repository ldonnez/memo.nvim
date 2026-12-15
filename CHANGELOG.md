# Changelog

## [0.26.1](https://github.com/ldonnez/memo.nvim/compare/v0.26.0...v0.26.1) (2026-12-15)


### Bug Fixes

* set refile filetype after BufReadPost ([c43eb68](https://github.com/ldonnez/memo.nvim/commit/c43eb686e54d0fa9130320d979e507607221239e))

## [0.26.0](https://github.com/ldonnez/memo.nvim/compare/v0.25.2...v0.26.0) (2026-12-14)


### ⚠ BREAKING CHANGES

* drop support nvim < 0.13

### Bug Fixes

* **autocmd:** cancel when buffer is deleted ([c26f88c](https://github.com/ldonnez/memo.nvim/commit/c26f88c2d9b98408c7b45bc07104685ab9a59b76))
* **autocmd:** drop buffer then show error ([4bd6e30](https://github.com/ldonnez/memo.nvim/commit/4bd6e30b1503f654ec311db617a95ddd6946e81f))
* avoid overwriting existing encrypted notes ([39a42f4](https://github.com/ldonnez/memo.nvim/commit/39a42f4d9be291b9c10630f490c6919c4019252e))
* reject writes to notes open in another buffer ([14563d5](https://github.com/ldonnez/memo.nvim/commit/14563d5912cbe8f110b717219c7aecf86d03723b))
* **template:** replace deprecated URI helper ([35a1756](https://github.com/ldonnez/memo.nvim/commit/35a1756a605862328cdb2c40f4593e30fcac914c))


### Code Refactoring

* drop support nvim &lt; 0.13 ([7259f6a](https://github.com/ldonnez/memo.nvim/commit/7259f6a92a9657393ee80872f59309ba9812b9fc))

## [0.25.2](https://github.com/ldonnez/memo.nvim/compare/v0.25.1...v0.25.2) (2026-11-19)


### Bug Fixes

* handle plaintext deletion failures ([714dda6](https://github.com/ldonnez/memo.nvim/commit/714dda63e94620651999f04d4713f6077a11e3db))
* report memo version command failures ([b28c747](https://github.com/ldonnez/memo.nvim/commit/b28c74766f354d0c92359141840e4562a2e111ac))

## [0.25.1](https://github.com/ldonnez/memo.nvim/compare/v0.25.0...v0.25.1) (2026-11-19)


### Bug Fixes

* normalize archive destination paths ([bd28fdb](https://github.com/ldonnez/memo.nvim/commit/bd28fdbb255b11905ce0b515684ffddbcdbc83e7))

## [0.25.0](https://github.com/ldonnez/memo.nvim/compare/v0.24.0...v0.25.0) (2026-11-19)


### Features

* configure archive directory ([fcf8c1a](https://github.com/ldonnez/memo.nvim/commit/fcf8c1a8a6cfb00e800607ff1c5e22bb91233ffd))

## [0.24.0](https://github.com/ldonnez/memo.nvim/compare/v0.23.2...v0.24.0) (2026-11-17)


### Features

* allow an explicit refile destination path ([144a1e0](https://github.com/ldonnez/memo.nvim/commit/144a1e078fbf660ef22727305c73cbb6f695a37b))


### Bug Fixes

* preserve source filetype when prompting for refile target ([608dcee](https://github.com/ldonnez/memo.nvim/commit/608dcee4b84376fe00a89cb144c4d243f95d539c))

## [0.23.2](https://github.com/ldonnez/memo.nvim/compare/v0.23.1...v0.23.2) (2026-11-17)


### Bug Fixes

* use destination filetype for refile buffer ([2ff9558](https://github.com/ldonnez/memo.nvim/commit/2ff9558f38840b0f05e46bf45f3b3d6d4ea91bca))

## [0.23.1](https://github.com/ldonnez/memo.nvim/compare/v0.23.0...v0.23.1) (2026-11-16)


### Bug Fixes

* set note filetype after read autocmds ([c55198d](https://github.com/ldonnez/memo.nvim/commit/c55198dba24204260aef377bdce4a3f90ecc9755))

## [0.23.0](https://github.com/ldonnez/memo.nvim/compare/v0.22.0...v0.23.0) (2026-10-30)


### Features

* expand note templates with contextual placeholders ([4cb9dac](https://github.com/ldonnez/memo.nvim/commit/4cb9dacb14667c830aad27bca135fc8473d466f6))
* support archive entry templates ([1fe58f0](https://github.com/ldonnez/memo.nvim/commit/1fe58f0d21c2463da28dd628a2a63b001b58d625))
* support Org-style timestamp placeholders ([3e2efd7](https://github.com/ldonnez/memo.nvim/commit/3e2efd755180d54600e1f1c7e117ac74e877262e))
* unify capture and refile workflows ([251a91c](https://github.com/ldonnez/memo.nvim/commit/251a91c8de70c5d4caa8d4ecb6eca1b55dbfe78b))


### Bug Fixes

* avoid duplicate separator before leading blank line ([73aaf1c](https://github.com/ldonnez/memo.nvim/commit/73aaf1c9531215dbc5e37c49c4d1e9617d7a7938))
* **refile:** allow new entries in the target buffer ([a3d904c](https://github.com/ldonnez/memo.nvim/commit/a3d904c73b24585df54224592236636f78d54455))

## [0.22.0](https://github.com/ldonnez/memo.nvim/compare/v0.21.2...v0.22.0) (2026-10-27)


### Features

* add refile selection workflow ([a7932b4](https://github.com/ldonnez/memo.nvim/commit/a7932b4cb596fc27031c97d269631d022780adaa))
* allow refile target_file ([4c04658](https://github.com/ldonnez/memo.nvim/commit/4c046580c55d357e0d19d9163ae94156eb9c3a22))
* support refile encryption mode ([1bbc42e](https://github.com/ldonnez/memo.nvim/commit/1bbc42e889c10272fcbc5ecbe2a574e14d854576))
* support refile padding ([bc84ef4](https://github.com/ldonnez/memo.nvim/commit/bc84ef4d16d2b2fdc6bd484ca9caa188838b2c3c))


### Bug Fixes

* create note backups exclusively ([1b75ed5](https://github.com/ldonnez/memo.nvim/commit/1b75ed536cff9ffdb5292e1fdc1f2b5dfe22f556))
* handle cancelled capture passphrase ([4fe8f7a](https://github.com/ldonnez/memo.nvim/commit/4fe8f7aa5b50139749042219e8a1edfc1916fbd5))
* preserve notes when replacement fails ([441ee0b](https://github.com/ldonnez/memo.nvim/commit/441ee0b2beaab60562df557fa9edeef288268b68))

## [0.21.2](https://github.com/ldonnez/memo.nvim/compare/v0.21.1...v0.21.2) (2026-10-26)


### Bug Fixes

* protect existing capture files during writes ([ee470df](https://github.com/ldonnez/memo.nvim/commit/ee470df3ddae8505f79ca98ae5da0e5a9abc045b))

## [0.21.1](https://github.com/ldonnez/memo.nvim/compare/v0.21.0...v0.21.1) (2026-10-26)


### Code Refactoring

* align archive helpers with note operations ([6fc5bd0](https://github.com/ldonnez/memo.nvim/commit/6fc5bd0bd0348d32a948185970c3d11a6412296e))

## [0.21.0](https://github.com/ldonnez/memo.nvim/compare/v0.20.0...v0.21.0) (2026-10-25)


### Features

* support top and bottom capture padding ([7c307e3](https://github.com/ldonnez/memo.nvim/commit/7c307e32ec70c31a7e471367655c25b4200a59c4))

## [0.20.0](https://github.com/ldonnez/memo.nvim/compare/v0.19.1...v0.20.0) (2026-10-25)


### ⚠ BREAKING CHANGES

* rename files_picker and scratch_files_picker to fiels and scratch_files

### Features

* add note archiving ([7671d35](https://github.com/ldonnez/memo.nvim/commit/7671d35d065f84370821b059e658dd32a2fe8949))


### Bug Fixes

* remove partial files when replacement raises ([9a5212b](https://github.com/ldonnez/memo.nvim/commit/9a5212b0095b1f145e7696a97e9e5e3cfb05c425))


### Code Refactoring

* rename files_picker and scratch_files_picker to fiels and scratch_files ([7589713](https://github.com/ldonnez/memo.nvim/commit/7589713420938f2842fd0bf2bbc56e43667cd1bf))

## [0.19.1](https://github.com/ldonnez/memo.nvim/compare/v0.19.0...v0.19.1) (2026-10-24)


### Documentation

* remove plural references to scratch pickers ([278f579](https://github.com/ldonnez/memo.nvim/commit/278f5796a5356205a9677c5d18d09f18a20cda83))

## [0.19.0](https://github.com/ldonnez/memo.nvim/compare/v0.18.1...v0.19.0) (2026-10-24)


### Features

* **scratch:** allow a content extension for scratch files ([d8e277e](https://github.com/ldonnez/memo.nvim/commit/d8e277e33841edcda8eab3e78c75ee63f678a969))

## [0.18.1](https://github.com/ldonnez/memo.nvim/compare/v0.18.0...v0.18.1) (2026-10-24)


### Code Refactoring

* ensure correct capture type ([8c9cad7](https://github.com/ldonnez/memo.nvim/commit/8c9cad723b964a39d92c5f5e58e04e01f5c5f984))

## [0.18.0](https://github.com/ldonnez/memo.nvim/compare/v0.17.7...v0.18.0) (2026-10-23)


### Features

* simplify scratch files feature ([cf00dc0](https://github.com/ldonnez/memo.nvim/commit/cf00dc0d79fdb712ce1d6256ed77215911ff03a6))


### Bug Fixes

* clear buffer when decrypting empty content ([1873d91](https://github.com/ldonnez/memo.nvim/commit/1873d91aa23669d0ea28705277bc90a6bedea47c))

## [0.17.7](https://github.com/ldonnez/memo.nvim/compare/v0.17.6...v0.17.7) (2026-10-20)


### Bug Fixes

* **security:** disable plaintext persistence before decryption ([fca593e](https://github.com/ldonnez/memo.nvim/commit/fca593e81371a437b1462889b33e70bdf876d478))
* **security:** disable undo files for capture buffers ([7b77eea](https://github.com/ldonnez/memo.nvim/commit/7b77eea7e507f2a4b4469e2accdd7650a24dadeb))

## [0.17.6](https://github.com/ldonnez/memo.nvim/compare/v0.17.5...v0.17.6) (2026-10-19)


### Bug Fixes

* **gpg:** pass note passphrases to memo over stdin ([23a7a58](https://github.com/ldonnez/memo.nvim/commit/23a7a587e022b0a2851f03eb531924cab703259d))
* recreate notes after deleting their files ([27096a8](https://github.com/ldonnez/memo.nvim/commit/27096a8257a0cafaa72b4d2f27e8d68db572158e))

## [0.17.5](https://github.com/ldonnez/memo.nvim/compare/v0.17.4...v0.17.5) (2026-10-18)


### Bug Fixes

* clear cached passphrase after failed decryption ([7a1a5ec](https://github.com/ldonnez/memo.nvim/commit/7a1a5ec4f66a4ccdd3b56ab8ad1ea31f540b67f0))
* ensure is_in_dir root dir handling ([5a5f43a](https://github.com/ldonnez/memo.nvim/commit/5a5f43a9b7745c687b29c48c64a8b30d6a7ff5de))
* escape autocmd path patterns ([5da0c43](https://github.com/ldonnez/memo.nvim/commit/5da0c43745ffe27239f6467b92181040f581b6f9))
* header_padding only when header present ([ee82b22](https://github.com/ldonnez/memo.nvim/commit/ee82b228b6ed071b0caecec3c5fe391ce9f3e594))
* **health:** guard memo version parsing ([dcb8213](https://github.com/ldonnez/memo.nvim/commit/dcb8213153fdf841da823d36f2b35063374880f2))
* **new_note:** does not re-encrypt when a new note is written again unchanged ([bf2c85d](https://github.com/ldonnez/memo.nvim/commit/bf2c85d1cf3c932938810425823e5e229eb9cfac))
* **note_backup:** roll back overwrites when the replacement fails ([5c607ea](https://github.com/ldonnez/memo.nvim/commit/5c607ea3bb9fcdc66650d3510553eb64eb7a3f0f))
* propagate useful GPG errors ([79b7f8f](https://github.com/ldonnez/memo.nvim/commit/79b7f8f6649f89e74131e4ecf1dc1f76c28836fd))
* **utils:** defer directory errors and return nil from load_plugin ([c35eb7d](https://github.com/ldonnez/memo.nvim/commit/c35eb7da2cc24bdbcfe678e64240348447529517))
* validate capture_file against notes_dir ([4a0ec2e](https://github.com/ldonnez/memo.nvim/commit/4a0ec2e834a9c5c2b8474d737a8480bbfebcea83))
* whitelist position/split of window opts ([339c43d](https://github.com/ldonnez/memo.nvim/commit/339c43df2d61c69eea8e8ea7f70ef33201d73bae))


### Code Refactoring

* simplify note buffer initialization ([0d4079b](https://github.com/ldonnez/memo.nvim/commit/0d4079b93a0fc7c431165d23e2e4477b4964d946))

## [0.17.4](https://github.com/ldonnez/memo.nvim/compare/v0.17.3...v0.17.4) (2026-10-16)


### Bug Fixes

* ensure encrypted note buffers use the custom BufWriteCmd ([73f6242](https://github.com/ldonnez/memo.nvim/commit/73f6242efcad3cd2c5fe448de1c09696b583a913))

## [0.17.3](https://github.com/ldonnez/memo.nvim/compare/v0.17.2...v0.17.3) (2026-10-14)


### Code Refactoring

* simplify fzf picker ([40eb817](https://github.com/ldonnez/memo.nvim/commit/40eb81797231360eb2c42152fb6d276f33b8cefb))

## [0.17.2](https://github.com/ldonnez/memo.nvim/compare/v0.17.1...v0.17.2) (2026-10-14)


### Bug Fixes

* avoid unnecessary fs calls ([a082d4e](https://github.com/ldonnez/memo.nvim/commit/a082d4eebe2487340fb67a92085142a472640213))
* read gpg packets only once ([56f2aef](https://github.com/ldonnez/memo.nvim/commit/56f2aef3ac679172f9c3f85574da9f6cc67ea811))

## [0.17.1](https://github.com/ldonnez/memo.nvim/compare/v0.17.0...v0.17.1) (2026-10-13)


### Bug Fixes

* ensure preview delay to keep UI smooth ([d693044](https://github.com/ldonnez/memo.nvim/commit/d693044c44e69fe14ce2537aec01545442050386))

## [0.17.0](https://github.com/ldonnez/memo.nvim/compare/v0.16.4...v0.17.0) (2026-10-13)


### Features

* add default timeout when decrypting ([24a3731](https://github.com/ldonnez/memo.nvim/commit/24a3731dcec839bb28bd95b4722ff3da713a6f40))
* add fzf-lua previewer of notes ([2800801](https://github.com/ldonnez/memo.nvim/commit/2800801b77fef3ea96fbd8191e34a014ac1d2a86))
* cache GPG key unlock status and file packets ([364ad92](https://github.com/ldonnez/memo.nvim/commit/364ad9253f1ff83b55d999a47606c6935556c81d))

## [0.16.4](https://github.com/ldonnez/memo.nvim/compare/v0.16.3...v0.16.4) (2026-10-13)


### Bug Fixes

* cleanup before before backup ([ac6908e](https://github.com/ldonnez/memo.nvim/commit/ac6908e44975533dca48e1270165181d4676194c))

## [0.16.3](https://github.com/ldonnez/memo.nvim/compare/v0.16.2...v0.16.3) (2026-10-12)


### Bug Fixes

* clean up existing buffer when overwriting a note ([3fa7e79](https://github.com/ldonnez/memo.nvim/commit/3fa7e79eb644f29bed6de8d1ddf68362c43cbdb2))

## [0.16.2](https://github.com/ldonnez/memo.nvim/compare/v0.16.1...v0.16.2) (2026-10-12)


### Bug Fixes

* clean up existing buffer when overwriting a note ([530c023](https://github.com/ldonnez/memo.nvim/commit/530c0232ef177ad9478bbe3d7500f5e579118845))

## [0.16.1](https://github.com/ldonnez/memo.nvim/compare/v0.16.0...v0.16.1) (2026-10-11)


### Bug Fixes

* force encryption of replacement, even if its content is unchanged ([12c035d](https://github.com/ldonnez/memo.nvim/commit/12c035da39dd9bd2f9155809aee5b50a47d84ec2))

## [0.16.0](https://github.com/ldonnez/memo.nvim/compare/v0.15.1...v0.16.0) (2026-10-11)


### Features

* restore existing note when overwriting fails ([443ce4c](https://github.com/ldonnez/memo.nvim/commit/443ce4c40493ea1a1a5eadccef88c77bd98e49ae))


### Bug Fixes

* directory creation can report success when it failed ([875cbd2](https://github.com/ldonnez/memo.nvim/commit/875cbd28221e80ddea531e45413086faf4b14a7f))
* don't expose passphrases in process arguments ([8a9bd64](https://github.com/ldonnez/memo.nvim/commit/8a9bd64844c0fec72477b85ca0000eb475b11b16))
* encrypts a zero-byte existing file in passphrase mode ([6336890](https://github.com/ldonnez/memo.nvim/commit/63368909c9c7da5e8c28d7cd4201bcab73a6cc65))
* execute BufWritePre before reading the lines to encrypt and calculating the final content hash ([c0a4e52](https://github.com/ldonnez/memo.nvim/commit/c0a4e52a873f54fb6cb3ca186d190905864dcc06))
* make scratch working-directories collision-free ([2031de2](https://github.com/ldonnez/memo.nvim/commit/2031de2674a72cacbe23b5bd77bcdc30d85bf8cd))

## [0.15.1](https://github.com/ldonnez/memo.nvim/compare/v0.15.0...v0.15.1) (2026-10-08)


### Code Refactoring

* track a new note's encryption mode in a write closure ([b4fb6e4](https://github.com/ldonnez/memo.nvim/commit/b4fb6e435fea377bf91c5d7efa85ba99b6ad6296))

## [0.15.0](https://github.com/ldonnez/memo.nvim/compare/v0.14.2...v0.15.0) (2026-10-07)


### Features

* **capture:** allow captures with a encryption mode ([c1a2269](https://github.com/ldonnez/memo.nvim/commit/c1a22699c776d45ee2ac508baab54b07a418a038))
* create passphrase notes from new_note and save_as_note ([69bc967](https://github.com/ldonnez/memo.nvim/commit/69bc967295df87012968bb573d300e6f519db2fb))
* **scratch:** accept window and encryption opts ([7500750](https://github.com/ldonnez/memo.nvim/commit/7500750adbe9f6a898454d6f974add7549ef3900))
* **template:** extract initial content ([03e1990](https://github.com/ldonnez/memo.nvim/commit/03e1990e6253ef96efe2ed2f44e19a5047cc94e9))

## [0.14.2](https://github.com/ldonnez/memo.nvim/compare/v0.14.1...v0.14.2) (2026-10-05)


### Bug Fixes

* drop a cached note passphrase when its buffer is wiped ([575d542](https://github.com/ldonnez/memo.nvim/commit/575d5426c91bd2ea8701a9550f05d1c684c84f6e))
* ensure pinentry is not called twice when decrypting symmetric files ([92d721b](https://github.com/ldonnez/memo.nvim/commit/92d721bcefc98cc0abb80ea7421d4b371449872a))

## [0.14.1](https://github.com/ldonnez/memo.nvim/compare/v0.14.0...v0.14.1) (2026-10-04)


### Bug Fixes

* drop a trailing slash from the notes dir ([509a7a4](https://github.com/ldonnez/memo.nvim/commit/509a7a4b790cd6c36bfd35c27be5272bda88e641))
* leaves directory in the notes dir to the directory handler ([91315a6](https://github.com/ldonnez/memo.nvim/commit/91315a678710151c70bcc4ef1c0c0fb7a433a465))
* read back the configured note extension ([9ac483c](https://github.com/ldonnez/memo.nvim/commit/9ac483c92e54aa738137d0439bf870f033e5aa84))
* reject an empty capture file ([74606a9](https://github.com/ldonnez/memo.nvim/commit/74606a9dd04f2ebef39d67698076faccc624d4b6))

## [0.14.0](https://github.com/ldonnez/memo.nvim/compare/v0.13.0...v0.14.0) (2026-10-03)


### ⚠ BREAKING CHANGES

* write to .asc extension instead of .gpg

### Features

* add memo version check ([aad54c7](https://github.com/ldonnez/memo.nvim/commit/aad54c73ef96b7f89d0e7bb494814297d0615907))
* open notes that are encrypted with a passphrase ([14cd61d](https://github.com/ldonnez/memo.nvim/commit/14cd61d87689252c46dc9c3cf14b515db89b3759))


### Bug Fixes

* do not allow empty or directory paths ([5bfa8d5](https://github.com/ldonnez/memo.nvim/commit/5bfa8d5620b96a607eb60e834b13a3e21a2bf476))
* silently returns "" for invalid paths (empty, absolute, traversal) ([3d2343c](https://github.com/ldonnez/memo.nvim/commit/3d2343c67572ea460c495b088bb85aa276a8418a))


### Code Refactoring

* write to .asc extension instead of .gpg ([3725cac](https://github.com/ldonnez/memo.nvim/commit/3725cac0650c2f928659ed862c3c2aec901b2792))

## [0.13.0](https://github.com/ldonnez/memo.nvim/compare/v0.12.3...v0.13.0) (2026-09-29)


### ⚠ BREAKING CHANGES

* name the capture template option `template`

### Features

* add fzf-lua picker for current cwd scratch files ([f420ceb](https://github.com/ldonnez/memo.nvim/commit/f420ceb847901bb313518c352e9b5654009db059))
* add g:memo_default_capture_file and the :Memo command ([98b527b](https://github.com/ldonnez/memo.nvim/commit/98b527bb7235897ed2c7e805683d43ce474fb313))
* add memo.open for opening a note by path ([967d2bf](https://github.com/ldonnez/memo.nvim/commit/967d2bfbec93d5f41a33a76038e122c9d9ac656b))
* add MemoNewNote for creating encrypted notes ([74cab4e](https://github.com/ldonnez/memo.nvim/commit/74cab4e226e29be47e031d3470577d4f90c14297))
* ask to overwrite an existing note in MemoNewNote ([3a97552](https://github.com/ldonnez/memo.nvim/commit/3a97552358cfeed37d289ef72f395d48c9c94b3d))
* default every window option ([1c04c98](https://github.com/ldonnez/memo.nvim/commit/1c04c98da96166357c492767a952303103397df0))
* insert a selection at the new note template cursor ([795d178](https://github.com/ldonnez/memo.nvim/commit/795d178583577949c5a378d51a1a1fe7493255b6))
* keep the capture template when capturing a selection ([e7587cc](https://github.com/ldonnez/memo.nvim/commit/e7587ccdb3f12ea964f8aa4cb6c1fcaac76d2fee))
* make save_as_note work on visual selection ([b7c761b](https://github.com/ldonnez/memo.nvim/commit/b7c761b02b25081ff8b783a2f0bf5d043d340028))
* make the window size a share of the screen ([39b289d](https://github.com/ldonnez/memo.nvim/commit/39b289d5687dbd339b22bbb0aa2051985bdc3577))
* open a new note in a split ([b0a5f32](https://github.com/ldonnez/memo.nvim/commit/b0a5f326f06f3b970d444d840c638994a30ecdff))
* prompt for the note path from the Lua API too ([dc9bfa6](https://github.com/ldonnez/memo.nvim/commit/dc9bfa6ec3323cb6fcbdf91b1df1c22c55a99665))
* seed new notes from a range or visual selection ([0ab740a](https://github.com/ldonnez/memo.nvim/commit/0ab740a483c5848d4713b61361830b781a511402))
* show readable cwd paths for scratch files in fzf-lua pickers ([c87e81b](https://github.com/ldonnez/memo.nvim/commit/c87e81b1365073d42131bc3d3d53b7f92e56e3f6))
* support opening a note in a tab ([c1dae5c](https://github.com/ldonnez/memo.nvim/commit/c1dae5c1577d25930b886b382ac77e7839054da3))


### Code Refactoring

* name the capture template option `template` ([5dd2fc0](https://github.com/ldonnez/memo.nvim/commit/5dd2fc099d070cc710f80a573e7a9c6aa8d39341))

## [0.12.3](https://github.com/ldonnez/memo.nvim/compare/v0.12.2...v0.12.3) (2026-09-20)


### Bug Fixes

* always decrypt gpg path ([5f5b94b](https://github.com/ldonnez/memo.nvim/commit/5f5b94b0fa10e50e612e6409749dd983c5e13968))
* always normalize buffer file to absolute path ([1dfb613](https://github.com/ldonnez/memo.nvim/commit/1dfb613e4a625d83ac85c916b41954c9e594b01c))
* **ci:** ensure checkout of same ref ([ae36338](https://github.com/ldonnez/memo.nvim/commit/ae3633882d7a21337c1bcc62d60ccbdbea398bce))
* defer error message ([e30fa4d](https://github.com/ldonnez/memo.nvim/commit/e30fa4db30dd30aff243671c21bafba15d194fca))
* don't delete gpg files in a similarly named directory ([d80e8aa](https://github.com/ldonnez/memo.nvim/commit/d80e8aae78503ea3d1e33d475cad2d487599ad7d))
* ensure capture window does not freeze when gpg errors occur ([3253b44](https://github.com/ldonnez/memo.nvim/commit/3253b44edd22476076194ba7af45e34132f9ad62))
* safely ignores the result when the buffer was closed ([90ddac4](https://github.com/ldonnez/memo.nvim/commit/90ddac42145d80f3414afe61043032c9cc2a749f))
* wipe buffer when gpg authentication fails ([e6d9234](https://github.com/ldonnez/memo.nvim/commit/e6d9234ef2d19691d845adb9e87a300fdb000eb2))

## [0.12.2](https://github.com/ldonnez/memo.nvim/compare/v0.12.1...v0.12.2) (2026-09-20)


### Documentation

* improve README to be consistent with vim docs ([90196bb](https://github.com/ldonnez/memo.nvim/commit/90196bbbf0158cdbc0d0575c8a57c8e349c27a50))

## [0.12.1](https://github.com/ldonnez/memo.nvim/compare/v0.12.0...v0.12.1) (2026-09-19)


### Bug Fixes

* avoid overlapping notes and scratch patterns in autocmd ([e733a32](https://github.com/ldonnez/memo.nvim/commit/e733a32aa4b37b85b74665510694a74607a5036c))
* only delete scratch files matching a pattern ([89cdbef](https://github.com/ldonnez/memo.nvim/commit/89cdbef639ed58f5771d89c3f6e9e9abf870af72))

## [0.12.0](https://github.com/ldonnez/memo.nvim/compare/v0.11.1...v0.12.0) (2026-09-19)


### Features

* add ignore patterns ([99ef65a](https://github.com/ldonnez/memo.nvim/commit/99ef65af2f8e4174039c1112ce1eea6ac9b1c2ad))

## [0.11.1](https://github.com/ldonnez/memo.nvim/compare/v0.11.0...v0.11.1) (2026-09-18)


### Bug Fixes

* ensure file path completion ([84d12d3](https://github.com/ldonnez/memo.nvim/commit/84d12d31f4f5fa115a4c97ded2b550f65220bcb1))

## [0.11.0](https://github.com/ldonnez/memo.nvim/compare/v0.10.0...v0.11.0) (2026-09-15)


### Features

* ask to overwrite when note already exists ([d754a9d](https://github.com/ldonnez/memo.nvim/commit/d754a9dc7805c6ebf19ce1ee920f6abce6b7d3c7))

## [0.10.0](https://github.com/ldonnez/memo.nvim/compare/v0.9.0...v0.10.0) (2026-09-14)


### Features

* don't delete scratch buffer when saving as note ([8d4a9b1](https://github.com/ldonnez/memo.nvim/commit/8d4a9b19caa26447967d23e91ab3a836b6c40da1))
* make scratch dir configurable with vim.g.memo_scratch_dir option ([b77666a](https://github.com/ldonnez/memo.nvim/commit/b77666afc07c891dc7eb415ecb85d2c69ada4150))
* show note path when saving buffer as note ([298fb68](https://github.com/ldonnez/memo.nvim/commit/298fb68c6f098701d7a13a9ea9aeff6422179705))

## [0.9.0](https://github.com/ldonnez/memo.nvim/compare/v0.8.0...v0.9.0) (2026-09-13)


### ⚠ BREAKING CHANGES

* drop conform integration

### Features

* add :MemoFiles cmd ([4adba6b](https://github.com/ldonnez/memo.nvim/commit/4adba6bb23eb016ae48e38c9c00a29d4bd35e992))
* add fzf-lua picker for scratch files ([bcda9ad](https://github.com/ldonnez/memo.nvim/commit/bcda9ad7b8ea172711340a362be761d92a7815d3))
* add save to note ([55b8c63](https://github.com/ldonnez/memo.nvim/commit/55b8c63051310c593bef37ea20f36fe479342fb0))
* capture with range selection ([9abc5bd](https://github.com/ldonnez/memo.nvim/commit/9abc5bd7e60392ec1eab01ccb47abdcccb5bfb22))
* encrypt any filetype in notes dir ([b39912b](https://github.com/ldonnez/memo.nvim/commit/b39912b1b568d3eca2c7732f00cfe53ebdd4395d))
* encrypted scratch buffers ([2e4d767](https://github.com/ldonnez/memo.nvim/commit/2e4d767f9e73a3eccb1c64dc98e9b29e8f383832))


### Code Refactoring

* drop conform integration ([d01d747](https://github.com/ldonnez/memo.nvim/commit/d01d747da07a4ff1be0bd3ada7a46ebbfab9b547))

## [0.8.0](https://github.com/ldonnez/memo.nvim/compare/v0.7.2...v0.8.0) (2026-05-26)


### ⚠ BREAKING CHANGES

* remove TODO picker logic

### Code Refactoring

* remove TODO picker logic ([e523150](https://github.com/ldonnez/memo.nvim/commit/e523150da8afd4e94ef22178c0dc46fff8703923))

## [0.7.2](https://github.com/ldonnez/memo.nvim/compare/v0.7.1...v0.7.2) (2026-05-05)


### Features

* show key name and email when asking for GPG passphrase ([330d20a](https://github.com/ldonnez/memo.nvim/commit/330d20a3f751497bb7edd46ceabe04dc08c98cd3))


### Bug Fixes

* correctly handle opening existing unencrypted file in notes dir ([ce461d9](https://github.com/ldonnez/memo.nvim/commit/ce461d949e4aac4b0b3341180108b5633e8af59e))
* ensure looking for exact key ID ([2e8fb09](https://github.com/ldonnez/memo.nvim/commit/2e8fb09cc8c2c6f931b894183b5bd5fbb40f8315))
* remove unnecessary colon when asking for passphrase ([170e67c](https://github.com/ldonnez/memo.nvim/commit/170e67c419e9ae9cc259ec70764dd9bde2a290c3))

## [0.7.1](https://github.com/ldonnez/memo.nvim/compare/v0.7.0...v0.7.1) (2026-05-04)


### Bug Fixes

* ensure correct autocmd events fire when reading/writing buffer ([82d71b6](https://github.com/ldonnez/memo.nvim/commit/82d71b6867fae671ccf5fee4869fbef716715a7e))

## [0.7.0](https://github.com/ldonnez/memo.nvim/compare/v0.6.1...v0.7.0) (2026-04-25)


### Features

* conform.nvim integration ([6b480dc](https://github.com/ldonnez/memo.nvim/commit/6b480dc8943302c8caed5ccfd12c0e31f5fdace5))

## [0.6.1](https://github.com/ldonnez/memo.nvim/compare/v0.6.0...v0.6.1) (2026-04-21)


### Bug Fixes

* don't set buffer type to acwrite ([8ff077e](https://github.com/ldonnez/memo.nvim/commit/8ff077e07917a19b433f0def92b8f25bb40dca3a))

## [0.6.0](https://github.com/ldonnez/memo.nvim/compare/v0.5.0...v0.6.0) (2026-04-11)


### ⚠ BREAKING CHANGES

* correctly lazy load plugin

### Features

* correctly lazy load plugin ([6182cbe](https://github.com/ldonnez/memo.nvim/commit/6182cbecc1f94e7c22a8be9a9df3566ba58a2e6d))


### Bug Fixes

* ensure correct type ([2029042](https://github.com/ldonnez/memo.nvim/commit/20290421a23eec41cb0d1004f653beeba17c6a9f))

## [0.5.0](https://github.com/ldonnez/memo.nvim/compare/v0.4.0...v0.5.0) (2026-01-12)


### Features

* **picker:** add multi-select support for quickfix export ([038b49c](https://github.com/ldonnez/memo.nvim/commit/038b49c13540255122f1dc713e080c7e2aa06a38))

## [0.4.0](https://github.com/ldonnez/memo.nvim/compare/v0.3.3...v0.4.0) (2026-01-11)


### ⚠ BREAKING CHANGES

* move fzf-lua files picker to pickers/fzf_lua.lua

### Features

* add fzf-lua picker to find todos in current buffer ([5ef1174](https://github.com/ldonnez/memo.nvim/commit/5ef1174c5d85bef2a600614c334f83e561c768d8))


### Code Refactoring

* move fzf-lua files picker to pickers/fzf_lua.lua ([71d9b4a](https://github.com/ldonnez/memo.nvim/commit/71d9b4acf6dca2ab9b723e315a7e5456fc278198))

## [0.3.3](https://github.com/ldonnez/memo.nvim/compare/v0.3.2...v0.3.3) (2026-01-04)


### Bug Fixes

* ensure no new lines are added when capturing ([5059b13](https://github.com/ldonnez/memo.nvim/commit/5059b13fd159d937ff6eaa53121c0d7a890378f8))
* ensure no new lines are appended when decrypting ([aeeb756](https://github.com/ldonnez/memo.nvim/commit/aeeb7561810455a8c77cb02d5f7718a7088e1021))
* ensure utf-8 encoding on buffers ([50ccfc9](https://github.com/ldonnez/memo.nvim/commit/50ccfc97ff14ffdcff0e60cd9ed93d500d253fb5))

## [0.3.2](https://github.com/ldonnez/memo.nvim/compare/v0.3.1...v0.3.2) (2026-01-02)


### Bug Fixes

* ensure loading encrypted buffers acts the same regular opening ([5e29968](https://github.com/ldonnez/memo.nvim/commit/5e29968d2ee30af9d7a8d4f07ac2ad92a8c08928))


### Code Refactoring

* simplify decrypting state ([3de4031](https://github.com/ldonnez/memo.nvim/commit/3de4031247231e124712410d6c772dd73d025282))

## [0.3.1](https://github.com/ldonnez/memo.nvim/compare/v0.3.0...v0.3.1) (2025-12-31)


### Bug Fixes

* don't write to buffer while decrypting ([c5303a6](https://github.com/ldonnez/memo.nvim/commit/c5303a6d54a1943abda64d9b5b681a8d76ec5658))

## [0.3.0](https://github.com/ldonnez/memo.nvim/compare/v0.2.0...v0.3.0) (2025-12-31)


### Features

* make capture window size and position configurable ([5da155e](https://github.com/ldonnez/memo.nvim/commit/5da155ec63b2e0864e5228cd3e13ed1e1ee2f4b2))

## [0.2.0](https://github.com/ldonnez/memo.nvim/compare/v0.1.1...v0.2.0) (2025-12-30)


### Features

* abort capture when window is empty or only contains header ([32eb2ea](https://github.com/ldonnez/memo.nvim/commit/32eb2ea7b9699a4976c2241d98f3a4afbbf05fb8))
* add basic capture templating ([58995a5](https://github.com/ldonnez/memo.nvim/commit/58995a5c3ef4fc7b819d42099ce52000cc761d14))
* add check for memo ([6e08f86](https://github.com/ldonnez/memo.nvim/commit/6e08f8607fb14174cd934e9ee7ffa0c32e6d0849))
* don't reencrypt buffer when no changes are made ([a6ce746](https://github.com/ldonnez/memo.nvim/commit/a6ce7468d5194ed11ba0c3d18189f4e1f035ea52))
* ensure git sync can be called by lua function ([72295f6](https://github.com/ldonnez/memo.nvim/commit/72295f6645555994a6bde64df574415c44dfe02f))
* ensure multiple keys work when asking for gpg password ([9b9cdfa](https://github.com/ldonnez/memo.nvim/commit/9b9cdfa4684939f1b495387647e258ef0b396813))
* ensure relative directories from capture file are created ([0e6830b](https://github.com/ldonnez/memo.nvim/commit/0e6830bddf295541025d92089e1044ecf176a285))
* make encryption/decryption non blocking ([54842cd](https://github.com/ldonnez/memo.nvim/commit/54842cd0111d0745b54948dc598fb3325f1f7a7d))


### Bug Fixes

* correctly determine filetype ([02e7cb0](https://github.com/ldonnez/memo.nvim/commit/02e7cb08135c111a459fd5969a9113fa245a9584))
* don't decrypt when file is empty or does not exist ([ab86a27](https://github.com/ldonnez/memo.nvim/commit/ab86a272bebfbb846cb68af5073c3e6423534218))
* don't expand default capture file opts with notes_dir ([a016662](https://github.com/ldonnez/memo.nvim/commit/a01666266d333fa9082202fcd501378c5de391e7))
* don't trigger decryption on non encrypted files ([98fe3cf](https://github.com/ldonnez/memo.nvim/commit/98fe3cf8b8c58a7b3bd3aeb44f441c86a3193a24))
* ensure correct filetype detection ([03172c1](https://github.com/ldonnez/memo.nvim/commit/03172c16905d4c175240908ac5c6f42a37900f80))
* ensure correct message ([ce9d695](https://github.com/ldonnez/memo.nvim/commit/ce9d69584e4a4a6a462452d48afa727d02d96268))
* ensure to strip empty lines from buffer ([b2c6df3](https://github.com/ldonnez/memo.nvim/commit/b2c6df34bf267252b84a7d4cc01fb9d3856bac38))
* immediately create capture file when it does not exist ([402f930](https://github.com/ldonnez/memo.nvim/commit/402f930d3f626825c0f9a16dd95d031f33188857))

## [0.1.1](https://github.com/ldonnez/memo.nvim/compare/v0.1.0...v0.1.1) (2025-12-24)


### Features

* decrypt and load when force editing file ([97d042a](https://github.com/ldonnez/memo.nvim/commit/97d042aa9a6df5a737160be9e3bbdc875a90dadc))


### Bug Fixes

* correct error message ([bbfd317](https://github.com/ldonnez/memo.nvim/commit/bbfd317b8af23c25615dddd82b2dd7426ce23483))
* correctly reload buffer when creating new file ([f9b4375](https://github.com/ldonnez/memo.nvim/commit/f9b437552626996f94c07a17513dc4614308372f))
* don't set buffer name when it already exists ([d204388](https://github.com/ldonnez/memo.nvim/commit/d204388844bf1456a1e0b9085996a9e1d322170a))
* prevent double buffer writes ([f618376](https://github.com/ldonnez/memo.nvim/commit/f6183760862474a886c96ac396671172ce41deb5))


### Code Refactoring

* use builtin fzf-lua files picker ([ae05abe](https://github.com/ldonnez/memo.nvim/commit/ae05abe30811d4853ee17a1b129a6e7428a9cf58))

## [0.1.0](https://github.com/ldonnez/memo.nvim/compare/v0.0.1...v0.1.0) (2025-12-23)


### Miscellaneous Chores

* **main:** add release please ([5f948af](https://github.com/ldonnez/memo.nvim/commit/5f948af22aacf1ba6a6c15b7bcd63ccea627b117))
