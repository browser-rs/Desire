-- v0.8.92 件 3：手机 ↔ Mac 的大文件中转（blob）。
-- 帧通道单帧 ≤32KB（remote_inbox），任意文件（默认 ≤100MB）走这里：内容与元信息都用
-- 远程会话密钥端到端加密，**服务器只见密文与大小**；落服务器本地卷
-- （DESIRE_REMOTE_BLOB_DIR），默认 7 天过期。Mac 落盘成功后删除；离线期间留在
-- 服务器，上线后按列表补投。
CREATE TABLE IF NOT EXISTS `remote_blobs` (
  `id` char(32) NOT NULL COMMENT 'uuid simple（32 位十六进制），也是磁盘文件名',
  `user_id` bigint NOT NULL,
  `desktop_device_id` varchar(64) NOT NULL COMMENT '所属桌面设备（配对时的 device id）',
  `recipient` varchar(16) NOT NULL DEFAULT 'desktop' COMMENT 'desktop = 给 Mac 的（手机发来的文件）；controller = 给手机的（Mac 发去的产物）',
  `meta` varchar(1024) NOT NULL DEFAULT '' COMMENT 'E2E 密文（base64）：文件名 / MIME / SHA-256；服务器不解读',
  `size` bigint NOT NULL COMMENT '密文字节数',
  `created_at` datetime(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  `expires_at` datetime(6) NOT NULL,
  PRIMARY KEY (`id`),
  KEY `idx_remote_blobs_user_created` (`user_id`, `created_at`),
  KEY `idx_remote_blobs_expires` (`expires_at`),
  CONSTRAINT `fk_remote_blobs_user` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;
