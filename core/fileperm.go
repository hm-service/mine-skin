package core

// DATA_DIR 与其中文件的权限约定。
// 这套约定只对 POSIX 平台有意义；Windows 没有对应语义，实现在 fileperm_windows.go 里退化。
const (
	DataDirPerm = 0o700 // 数据目录：只有属主能进
	SecretPerm  = 0o600 // 私钥、数据库（含 -wal / -shm）
	PublicPerm  = 0o644 // 公钥：它本身就是公开信息
)
