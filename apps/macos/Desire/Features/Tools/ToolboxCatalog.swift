import Foundation

/// 工具分类（v0.8.27）：页面左栏分组与首页卡片网格都用它排序。
enum ToolCategory: String, CaseIterable, Identifiable {
    case calc
    case time
    case codec
    case dev
    case text
    case generate
    case media
    case document
    case security

    var id: String { rawValue }

    var title: String {
        switch self {
        case .calc: return String(localized: "Calculators")
        case .time: return String(localized: "Time & Units")
        case .codec: return String(localized: "Encoding")
        case .dev: return String(localized: "Developer")
        case .text: return String(localized: "Text")
        case .generate: return String(localized: "Generate & Graphics")
        case .media: return String(localized: "Media")
        case .document: return String(localized: "Documents")
        case .security: return String(localized: "Security & Checks")
        }
    }

    var icon: String {
        switch self {
        case .calc: return "function"
        case .time: return "clock"
        case .codec: return "arrow.left.arrow.right"
        case .dev: return "hammer"
        case .text: return "textformat"
        case .generate: return "wand.and.stars"
        case .media: return "film"
        case .document: return "doc.on.doc"
        case .security: return "lock.shield"
        }
    }
}

/// 工具注册表（v0.8.27）：id 稳定、可深链（desire://tools/<id>）。
/// 新增工具 = 这里加一个 case + ToolsPageView 的 switch 加一行。
enum ToolID: String, CaseIterable, Identifiable {
    // 计算
    case mortgage, savings, percent, scientific, bmi
    // 时间与换算
    case timestamp, date, units, number, color
    // 编码
    case base64, url, html, unicode, hex
    // 开发
    case hash, json, regex, jwt, uuid
    // 文本
    case text
    // 生成与图形
    case qr, password
    // 扩展批（2026-10-30）
    case random, imageConvert
    case morse, dataURI, width, csvJSON
    case diff, xml, sql, urlParse, cidr, httpStatus, mime, userAgent, cron
    case aes, hmac, fileHash, idCard, luhn
    // 第三批（v0.8.27）
    case roman, excelColumn, crc32, sha3, base58
    case regexReplace, markdown, ascii, lorem, httpHeaders
    case fileInfo, discount, billSplit, barcode
    // 媒体批（v0.8.27）：剪切/拼接/提音轨
    case videoEditor, audioEditor
    // 媒体转码 + GIF（v0.8.38）
    case mediaConvert, videoGIF
    // 文档批（v0.8.33）：PDF / OCR / 字幕
    case pdfMerge, pdfSplit, pdfRotate, pdfToImages, imagesToPDF
    case imageOCR, subtitle
    // 开发批（v0.8.33）：Base32 / TOTP / JSONPath / 结构化 / chmod / 浮点 / ULID
    case base32, totp, jsonPath, structuredData, chmod, floatBits, ulid
    // 文本批（v0.8.33）：时区 / 简繁 / 拼音 / 中文排版 / 对比度 / 二维码识别
    case timezone, zhConvert, pinyin, zhTypography, contrast, qrDecode
    // 文件批（v0.8.33）：批量重命名 / 压缩解压
    case batchRename, archive
    /// Office 批量转换 UI 入口（v0.8.64 批 5；引擎/桥/Agent 工具 0.8.40 已有）。
    case officeBatch
    /// 批量纯工具（v0.8.51）：正则替换 / 哈希 / 编码转换，逐文件进 Jobs。
    case batchTools
    // 流水线（v0.8.38 A5）
    case pipeline
    /// API 调试面板（v0.9.44）：HTTP / SSE / WebSocket + AI。
    case apiDebug

    var id: String { rawValue }

    var category: ToolCategory {
        switch self {
        case .mortgage, .savings, .percent, .scientific, .bmi: return .calc
        case .timestamp, .date, .units, .number, .color, .timezone: return .time
        case .base64, .url, .html, .unicode, .hex: return .codec
        case .hash, .json, .regex, .jwt, .uuid: return .dev
        case .base32, .totp, .jsonPath, .structuredData, .chmod, .floatBits, .ulid: return .dev
        case .text, .zhConvert, .pinyin, .zhTypography: return .text
        case .qr, .password, .random, .contrast: return .generate
        case .qrDecode: return .codec
        case .videoEditor, .audioEditor, .imageConvert, .subtitle,
             .mediaConvert, .videoGIF: return .media
        case .pdfMerge, .pdfSplit, .pdfRotate, .pdfToImages, .imagesToPDF, .imageOCR,
             .batchRename, .archive, .batchTools, .officeBatch: return .document
        case .morse, .dataURI, .width, .csvJSON: return .codec
        case .diff, .xml, .sql, .urlParse, .cidr, .httpStatus, .mime, .userAgent, .cron: return .dev
        case .pipeline: return .dev
        case .apiDebug: return .dev
        case .aes, .hmac, .fileHash, .idCard, .luhn: return .security
        case .roman, .excelColumn, .crc32, .sha3, .base58: return .codec
        case .regexReplace, .markdown, .ascii, .lorem, .httpHeaders: return .dev
        case .fileInfo: return .security
        case .discount, .billSplit: return .calc
        case .barcode: return .generate
        }
    }

    var title: String {
        switch self {
        case .hash: return String(localized: "Hash")
        case .timestamp: return String(localized: "Timestamp")
        case .base64: return String(localized: "Base64")
        case .url: return String(localized: "URL Encode")
        case .json: return String(localized: "JSON")
        case .text: return String(localized: "Text")
        case .number: return String(localized: "Number Bases")
        case .uuid: return String(localized: "UUID")
        case .color: return String(localized: "Color")
        case .qr: return String(localized: "QR Code")
        case .password: return String(localized: "Password")
        case .jwt: return String(localized: "JWT")
        case .mortgage: return String(localized: "Mortgage")
        case .savings: return String(localized: "Savings")
        case .percent: return String(localized: "Percentages")
        case .scientific: return String(localized: "Scientific Calculator")
        case .bmi: return String(localized: "BMI")
        case .date: return String(localized: "Date")
        case .units: return String(localized: "Unit Converter")
        case .html: return String(localized: "HTML Entities")
        case .unicode: return String(localized: "Unicode Escape")
        case .hex: return String(localized: "Hex Codec")
        case .regex: return String(localized: "Regex Test")
        case .random: return String(localized: "Random")
        case .imageConvert: return String(localized: "Image Convert")
        case .morse: return String(localized: "Morse Code")
        case .dataURI: return String(localized: "Data URI")
        case .width: return String(localized: "Full/Half Width")
        case .csvJSON: return String(localized: "CSV ↔ JSON")
        case .diff: return String(localized: "Text Diff")
        case .xml: return String(localized: "XML")
        case .sql: return String(localized: "SQL Formatter")
        case .urlParse: return String(localized: "URL Parser")
        case .cidr: return String(localized: "IP / CIDR")
        case .httpStatus: return String(localized: "HTTP Status")
        case .mime: return String(localized: "MIME Types")
        case .userAgent: return String(localized: "User Agent")
        case .cron: return String(localized: "Cron")
        case .aes: return String(localized: "AES Encrypt")
        case .hmac: return String(localized: "HMAC-SHA256")
        case .fileHash: return String(localized: "File Hash")
        case .idCard: return String(localized: "ID Card Check")
        case .luhn: return String(localized: "Luhn Check")
        case .roman: return String(localized: "Roman Numerals")
        case .excelColumn: return String(localized: "Excel Column")
        case .crc32: return String(localized: "CRC32")
        case .sha3: return String(localized: "SHA-3")
        case .base58: return String(localized: "Base58")
        case .regexReplace: return String(localized: "Regex Replace")
        case .markdown: return String(localized: "Markdown → HTML")
        case .ascii: return String(localized: "ASCII Table")
        case .lorem: return String(localized: "Placeholder Text")
        case .httpHeaders: return String(localized: "HTTP Headers")
        case .fileInfo: return String(localized: "File Info")
        case .discount: return String(localized: "Discount")
        case .billSplit: return String(localized: "Bill Split")
        case .barcode: return String(localized: "Barcode")
        case .videoEditor: return String(localized: "Video Editor")
        case .audioEditor: return String(localized: "Audio Editor")
        case .mediaConvert: return String(localized: "Media Convert")
        case .videoGIF: return String(localized: "Video → GIF")
        case .pdfMerge: return String(localized: "PDF Merge")
        case .pdfSplit: return String(localized: "PDF Split")
        case .pdfRotate: return String(localized: "PDF Rotate")
        case .pdfToImages: return String(localized: "PDF to Images")
        case .imagesToPDF: return String(localized: "Images to PDF")
        case .imageOCR: return String(localized: "Text Recognition (OCR)")
        case .subtitle: return String(localized: "Subtitle Converter")
        case .base32: return String(localized: "Base32")
        case .totp: return String(localized: "TOTP")
        case .jsonPath: return String(localized: "JSONPath")
        case .structuredData: return String(localized: "Structured Data")
        case .chmod: return String(localized: "chmod")
        case .floatBits: return String(localized: "IEEE 754")
        case .ulid: return String(localized: "ULID")
        case .timezone: return String(localized: "Time Zone")
        case .zhConvert: return String(localized: "Simplified ↔ Traditional")
        case .pinyin: return String(localized: "Pinyin")
        case .zhTypography: return String(localized: "Chinese Typography")
        case .contrast: return String(localized: "Contrast Checker")
        case .qrDecode: return String(localized: "Barcode Scanner")
        case .batchRename: return String(localized: "Batch Rename")
        case .officeBatch: return String(localized: "Office Batch Convert")
        case .batchTools: return String(localized: "Batch Tools")
        case .archive: return String(localized: "Archive")
        case .pipeline: return String(localized: "Pipeline")
        case .apiDebug: return String(localized: "API Debugger")
        }
    }

    var subtitle: String {
        switch self {
        case .hash: return String(localized: "MD5 / SHA-1 / SHA-256 / SHA-512 digests of text")
        case .timestamp: return String(localized: "Convert between Unix time (seconds/milliseconds) and dates")
        case .base64: return String(localized: "Encode or decode Base64, optionally URL-safe")
        case .url: return String(localized: "Percent-encode or decode URLs and query values")
        case .json: return String(localized: "Format, minify, sort keys, validate or tabulate JSON")
        case .text: return String(localized: "Case conversion, line sorting/deduping and text stats")
        case .number: return String(localized: "Convert between decimal, hex, binary and octal")
        case .uuid: return String(localized: "Generate one or more random UUID v4 values")
        case .color: return String(localized: "Convert between HEX and RGB colors")
        case .qr: return String(localized: "Turn text or a URL into a QR code image")
        case .password: return String(localized: "Generate strong random passwords")
        case .jwt: return String(localized: "Decode a JWT header and payload (no signature check)")
        case .mortgage: return String(localized: "Monthly payment, total interest and a full amortization schedule (equal payment / equal principal)")
        case .savings: return String(localized: "Compound or simple interest, with optional monthly contributions")
        case .percent: return String(localized: "Percent of a value, ratio, and percentage change")
        case .scientific: return String(localized: "Evaluate arithmetic expressions with functions and constants")
        case .bmi: return String(localized: "Body mass index from height and weight")
        case .date: return String(localized: "Days between dates, business days and date arithmetic")
        case .units: return String(localized: "Length, weight, temperature, area, volume, speed, data and time")
        case .html: return String(localized: "Escape or unescape HTML entities")
        case .unicode: return String(localized: "Convert text to \\uXXXX escapes and back (surrogate pairs supported)")
        case .hex: return String(localized: "Convert text to hex bytes and back")
        case .regex: return String(localized: "Test a regular expression against text")
        case .random: return String(localized: "Random strings and numbers")
        case .imageConvert: return String(localized: "Convert an image and/or downscale its longest side")
        case .morse: return String(localized: "Encode text to Morse code and back")
        case .dataURI: return String(localized: "Text or files to data: URIs and back")
        case .width: return String(localized: "Convert between full-width and half-width characters")
        case .csvJSON: return String(localized: "Convert CSV to JSON or JSON to CSV")
        case .diff: return String(localized: "Compare two texts line by line")
        case .xml: return String(localized: "Format, compact or validate XML")
        case .sql: return String(localized: "Uppercase keywords and break SQL into clauses")
        case .urlParse: return String(localized: "Break a URL into scheme, host, path and query")
        case .cidr: return String(localized: "IPv4 network, broadcast, mask and host range")
        case .httpStatus: return String(localized: "Look up common HTTP status codes")
        case .mime: return String(localized: "Extension ↔ MIME type lookup")
        case .userAgent: return String(localized: "Guess browser, OS and engine from a UA string")
        case .cron: return String(localized: "Explain a 5-field cron expression and show next runs")
        case .aes: return String(localized: "AES-GCM encrypt/decrypt with a passphrase (PBKDF2)")
        case .hmac: return String(localized: "HMAC-SHA256 signature of text with a key")
        case .fileHash: return String(localized: "MD5/SHA hashes of a local file")
        case .idCard: return String(localized: "Validate a Chinese 18-digit ID number")
        case .luhn: return String(localized: "Validate a card number or compute its check digit")
        case .roman: return String(localized: "Convert between Roman numerals and Arabic numbers (1–3999)")
        case .excelColumn: return String(localized: "Excel column letters ↔ column number (A=1, ZZ=702)")
        case .crc32: return String(localized: "CRC-32 checksum of text or a file")
        case .sha3: return String(localized: "SHA3-256 / SHA3-512 hashes")
        case .base58: return String(localized: "Base58 encode/decode (Bitcoin alphabet)")
        case .regexReplace: return String(localized: "Replace text with a regular expression and a template ($1, $2…)")
        case .markdown: return String(localized: "Convert Markdown to HTML (headings, lists, inline styles)")
        case .ascii: return String(localized: "Look up ASCII codes and control characters")
        case .lorem: return String(localized: "Generate placeholder text in English or Chinese")
        case .httpHeaders: return String(localized: "Common HTTP request/response headers explained")
        case .fileInfo: return String(localized: "File size, type, dates and image EXIF summary")
        case .discount: return String(localized: "Discounted price from the original and a percentage")
        case .billSplit: return String(localized: "Split a bill with tip across N people")
        case .barcode: return String(localized: "Generate a Code128 barcode image from text")
        case .videoEditor: return String(localized: "Trim a segment or merge multiple video clips (ffmpeg handles exotic containers)")
        case .audioEditor: return String(localized: "Trim or merge audio, or extract the audio track of a video as m4a")
        case .mediaConvert: return String(localized: "Convert video/audio to MP4, WebM, MOV, M4A or MP3 with ffmpeg")
        case .videoGIF: return String(localized: "Turn a video segment into a GIF with custom width and frame rate")
        case .pdfMerge: return String(localized: "Merge PDFs in any order, keeping outlines where possible")
        case .pdfSplit: return String(localized: "Extract page ranges or write one file per page")
        case .pdfRotate: return String(localized: "Rotate selected pages by 90°, 180° or 270°")
        case .pdfToImages: return String(localized: "Render PDF pages to PNG or JPEG at 72/144/300 DPI")
        case .imagesToPDF: return String(localized: "Combine images into one PDF (A4 fit or original size)")
        case .imageOCR: return String(localized: "Recognize text in images and PDFs on this Mac (Chinese + English)")
        case .subtitle: return String(localized: "Convert SRT / VTT / ASS, shift timing or merge a bilingual track")
        case .base32: return String(localized: "RFC 4648 Base32 encoding and decoding")
        case .totp: return String(localized: "Time-based one-time codes from a Base32 secret, computed on this Mac")
        case .jsonPath: return String(localized: "Query JSON with a JSONPath subset")
        case .structuredData: return String(localized: "Convert JSON to plist (XML/binary), plist to JSON, or YAML to JSON")
        case .chmod: return String(localized: "Convert between octal, rwx flags and symbolic permissions")
        case .floatBits: return String(localized: "Inspect float32/float64 bit patterns, endianness and fields")
        case .ulid: return String(localized: "Generate sortable ULIDs (48-bit timestamp + 80-bit randomness)")
        case .timezone: return String(localized: "Convert a wall-clock time between time zones, with DST and offsets")
        case .zhConvert: return String(localized: "Convert Chinese text between Simplified and Traditional characters")
        case .pinyin: return String(localized: "Romanize Chinese text with tone marks, plain pinyin or initials")
        case .zhTypography: return String(localized: "Add CJK/Latin spacing, normalize punctuation and clean up lines")
        case .contrast: return String(localized: "WCAG contrast ratio with AA/AAA ratings and a small palette")
        case .qrDecode: return String(localized: "Decode QR codes and barcodes from an image or the clipboard")
        case .batchRename: return String(localized: "Rename many files with find/replace, numbering, dates and a live conflict preview")
        case .officeBatch: return String(localized: "Convert a folder of documents, images, spreadsheets and slides in one queue — outputs land in Converted/")
        case .batchTools: return String(localized: "Run regex replace, hashing or encoding conversion across many files; every run lands in Jobs with per-file results")
        case .archive: return String(localized: "Create ZIP/TAR.GZ archives or extract them with zip-slip protection")
        case .pipeline: return String(localized: "Chain text tools into one reusable flow, with each step feeding the next")
        case .apiDebug: return String(localized: "Test HTTP, SSE and WebSocket APIs with collections, environments, and AI assistance")
        }
    }

    var icon: String {
        switch self {
        case .hash: return "number"
        case .timestamp: return "clock"
        case .base64: return "arrow.left.arrow.right"
        case .url: return "link"
        case .json: return "curlybraces"
        case .text: return "textformat"
        case .number: return "function"
        case .uuid: return "square.grid.2x2"
        case .color: return "paintpalette"
        case .qr: return "qrcode"
        case .password: return "key"
        case .jwt: return "ticket"
        case .mortgage: return "house"
        case .savings: return "banknote"
        case .percent: return "percent"
        case .scientific: return "plus.forwardslash.minus"
        case .bmi: return "heart.text.square"
        case .date: return "calendar"
        case .units: return "ruler"
        case .html: return "chevron.left.forwardslash.chevron.right"
        case .unicode: return "globe.asia.australia"
        case .hex: return "number.square"
        case .regex: return "magnifyingglass.circle"
        case .random: return "dice"
        case .imageConvert: return "photo.on.rectangle.angled"
        case .morse: return "dot.radiowaves.left.and.right"
        case .dataURI: return "doc.badge.gearshape"
        case .width: return "arrow.left.and.right.square"
        case .csvJSON: return "tablecells"
        case .diff: return "plusminus.circle"
        case .xml: return "chevron.left.forwardslash.chevron.right"
        case .sql: return "cylinder"
        case .urlParse: return "link.badge.plus"
        case .cidr: return "network"
        case .httpStatus: return "number.circle"
        case .mime: return "doc.questionmark"
        case .userAgent: return "person.crop.circle.badge.questionmark"
        case .cron: return "calendar.badge.clock"
        case .aes: return "lock"
        case .hmac: return "signature"
        case .fileHash: return "doc.badge.ellipsis"
        case .idCard: return "person.text.rectangle"
        case .luhn: return "creditcard"
        case .roman: return "textformat.123"
        case .excelColumn: return "tablecells.badge.ellipsis"
        case .crc32: return "number"
        case .sha3: return "number.square"
        case .base58: return "arrow.left.arrow.right.square"
        case .regexReplace: return "arrow.triangle.swap"
        case .markdown: return "doc.richtext"
        case .ascii: return "textformat.size"
        case .lorem: return "text.justify"
        case .httpHeaders: return "list.bullet.rectangle"
        case .fileInfo: return "doc.text.magnifyingglass"
        case .discount: return "percent"
        case .billSplit: return "person.2"
        case .barcode: return "barcode"
        case .videoEditor: return "film.stack"
        case .audioEditor: return "waveform"
        case .mediaConvert: return "arrow.triangle.2.circlepath"
        case .videoGIF: return "photo.stack"
        case .pdfMerge: return "doc.on.doc"
        case .pdfSplit: return "scissors"
        case .pdfRotate: return "arrow.clockwise"
        case .pdfToImages: return "photo.on.rectangle"
        case .imagesToPDF: return "doc.richtext"
        case .imageOCR: return "text.viewfinder"
        case .subtitle: return "captions.bubble"
        case .base32: return "textformat.abc"
        case .totp: return "clock.arrow.circlepath"
        case .jsonPath: return "curlybraces.square"
        case .structuredData: return "doc.on.doc"
        case .chmod: return "lock.rectangle"
        case .floatBits: return "number.square"
        case .ulid: return "list.number"
        case .timezone: return "globe"
        case .zhConvert: return "character.book.closed"
        case .pinyin: return "textformat.abc"
        case .zhTypography: return "text.alignleft"
        case .contrast: return "circle.lefthalf.filled"
        case .qrDecode: return "qrcode.viewfinder"
        case .batchRename: return "character.cursor.ibeam"
        case .officeBatch: return "doc.on.doc.magnifyingglass"
        case .batchTools: return "square.stack.3d.up"
        case .archive: return "archivebox"
        case .pipeline: return "point.topleft.down.to.point.bottomright.curvepath"
        case .apiDebug: return "network"
        }
    }

    /// 搜索命中：英文 id/标题/副标题 + 常用中文关键词。
    var searchText: String {
        let keywords: [String]
        switch self {
        case .mortgage: keywords = ["房贷", "贷款", "按揭", "利息", "还款", "等额本息", "等额本金"]
        case .savings: keywords = ["存款", "储蓄", "复利", "利息", "定投"]
        case .percent: keywords = ["百分比", "占比", "增长率", "折扣"]
        case .scientific: keywords = ["计算器", "表达式", "算术", "科学计算"]
        case .bmi: keywords = ["体重", "身高", "健康", "肥胖"]
        case .date: keywords = ["日期", "天数", "工作日", "相差"]
        case .units: keywords = ["单位", "换算", "长度", "重量", "温度", "面积", "体积", "速度", "存储"]
        case .html: keywords = ["实体", "转义", "html", "&amp;"]
        case .unicode: keywords = ["转义", "编码", "unicode", "emoji"]
        case .hex: keywords = ["十六进制", "hex", "字节"]
        case .regex: keywords = ["正则", "匹配", "regex"]
        case .timestamp: keywords = ["时间戳", "unix", "日期", "毫秒"]
        case .base64: keywords = ["编码", "解码", "base64"]
        case .url: keywords = ["编码", "解码", "url", "百分号"]
        case .json: keywords = ["格式化", "校验", "压缩", "json"]
        case .hash: keywords = ["摘要", "哈希", "md5", "sha"]
        case .jwt: keywords = ["令牌", "token", "jwt"]
        case .uuid: keywords = ["唯一", "uuid"]
        case .color: keywords = ["颜色", "色值", "rgb", "hex"]
        case .qr: keywords = ["二维码", "qr", "生成"]
        case .password: keywords = ["密码", "随机", "生成"]
        case .text: keywords = ["文本", "大小写", "排序", "去重", "统计"]
        case .number: keywords = ["进制", "二进制", "十六进制", "八进制"]
        case .random: keywords = ["随机", "抽签", "验证码", "random"]
        case .imageConvert: keywords = ["图片", "转换", "压缩", "jpg", "png", "heic"]
        case .morse: keywords = ["摩斯", "电码", "morse"]
        case .dataURI: keywords = ["data uri", "base64", "内联", "图片"]
        case .width: keywords = ["全角", "半角", "width"]
        case .csvJSON: keywords = ["csv", "json", "表格", "转换"]
        case .diff: keywords = ["对比", "差异", "diff", "比较"]
        case .xml: keywords = ["xml", "格式化", "校验"]
        case .sql: keywords = ["sql", "格式化", "数据库"]
        case .urlParse: keywords = ["url", "解析", "参数", "查询"]
        case .cidr: keywords = ["ip", "cidr", "子网", "网段", "掩码"]
        case .httpStatus: keywords = ["状态码", "http", "404", "500"]
        case .mime: keywords = ["mime", "类型", "扩展名"]
        case .userAgent: keywords = ["ua", "浏览器", "user agent"]
        case .cron: keywords = ["cron", "定时", "计划", "表达式"]
        case .aes: keywords = ["加密", "解密", "aes", "对称"]
        case .hmac: keywords = ["签名", "hmac", "密钥"]
        case .fileHash: keywords = ["文件", "摘要", "哈希", "md5", "sha"]
        case .idCard: keywords = ["身份证", "校验", "生日"]
        case .luhn: keywords = ["银行卡", "信用卡", "校验位", "luhn"]
        case .roman: keywords = ["罗马数字", "roman", "数字"]
        case .excelColumn: keywords = ["excel", "列号", "a1", "表格"]
        case .crc32: keywords = ["crc32", "校验", "哈希"]
        case .sha3: keywords = ["sha3", "哈希", "摘要"]
        case .base58: keywords = ["base58", "bitcoin", "编码"]
        case .regexReplace: keywords = ["正则", "替换", "regex", "replace"]
        case .markdown: keywords = ["markdown", "html", "预览", "转换"]
        case .ascii: keywords = ["ascii", "码表", "字符"]
        case .lorem: keywords = ["占位", "假文", "lorem", "placeholder"]
        case .httpHeaders: keywords = ["http", "头", "header", "缓存"]
        case .fileInfo: keywords = ["文件", "信息", "exif", "大小", "类型"]
        case .discount: keywords = ["折扣", "打折", "优惠"]
        case .billSplit: keywords = ["aa", "分账", "小费", "平摊"]
        case .barcode: keywords = ["条码", "code128", "barcode"]
        case .videoEditor: keywords = ["视频", "剪辑", "剪切", "拼接", "合并", "裁剪", "trim", "merge", "video"]
        case .audioEditor: keywords = ["音频", "剪辑", "剪切", "拼接", "提取", "音轨", "mp3", "m4a", "audio"]
        case .mediaConvert: keywords = ["转码", "转换", "格式", "视频", "音频", "mp4", "webm", "mov", "m4a", "mp3", "convert", "transcode"]
        case .videoGIF: keywords = ["gif", "动图", "表情包", "视频", "转gif", "帧率", "宽度", "video"]
        case .pdfMerge: keywords = ["pdf", "合并", "拼接", "合并pdf", "merge", "文档"]
        case .pdfSplit: keywords = ["pdf", "拆分", "分割", "提取", "页", "split"]
        case .pdfRotate: keywords = ["pdf", "旋转", "转向", "rotate"]
        case .pdfToImages: keywords = ["pdf", "图片", "导出", "png", "jpg", "dpi", "渲染"]
        case .imagesToPDF: keywords = ["图片", "pdf", "合成", "相册", "转换"]
        case .imageOCR: keywords = ["ocr", "识别", "文字", "提取", "图片", "pdf", "text recognition"]
        case .subtitle: keywords = ["字幕", "srt", "vtt", "ass", "转换", "双语", "偏移", "subtitle"]
        case .base32: keywords = ["base32", "编码", "解码", "totp"]
        case .totp: keywords = ["totp", "动态验证码", "两步验证", "2fa", "验证码"]
        case .jsonPath: keywords = ["jsonpath", "json", "查询", "路径"]
        case .structuredData: keywords = ["plist", "yaml", "json", "转换", "结构化", "配置文件"]
        case .chmod: keywords = ["chmod", "权限", "755", "rwx", "unix"]
        case .floatBits: keywords = ["ieee", "浮点", "float", "位模式", "十六进制"]
        case .ulid: keywords = ["ulid", "唯一", "id", "时间序"]
        case .timezone: keywords = ["时区", "世界时钟", "time zone", "utc", "时差"]
        case .zhConvert: keywords = ["简繁", "繁体", "简体", "转换", "traditional", "simplified"]
        case .pinyin: keywords = ["拼音", "pinyin", "注音", "首字母"]
        case .zhTypography: keywords = ["中文排版", "标点", "空格", "全角", "排版"]
        case .contrast: keywords = ["对比度", "wcag", "无障碍", "配色", "aa", "aaa"]
        case .qrDecode: keywords = ["二维码", "条码", "扫描", "识别", "qr", "barcode"]
        case .batchRename: keywords = ["批量", "重命名", "改名", "rename", "正则", "序号"]
        case .officeBatch: keywords = ["批量转换", "格式转换", "office", "convert", "文件夹", "文档", "转pdf"]
        case .batchTools: keywords = ["批量", "正则", "替换", "哈希", "编码", "转换", "batch", "regex", "hash", "encoding"]
        case .archive: keywords = ["压缩", "解压", "zip", "tar", "gz", "归档", "archive"]
        case .pipeline: keywords = ["流水线", "管道", "多步", "批量", "pipeline", "chain", "workflow"]
        case .apiDebug: keywords = ["api", "接口", "调试", "测试", "请求", "响应", "postman", "apifox", "http", "sse", "websocket", "ws", "curl", "rest", "graphql"]
        }
        return ([rawValue, title, subtitle] + keywords).joined(separator: " ")
    }
}
