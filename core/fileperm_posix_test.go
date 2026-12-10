//go:build !windows

package core_test

import (
	"os"
	"path/filepath"
	"testing"

	"mine-skin/core"
)

// 权限收紧只改权限，不碰内容。
func TestTightenPerm(t *testing.T) {
	t.Parallel()

	path := filepath.Join(t.TempDir(), "secret.pem")
	if err := os.WriteFile(path, []byte("x"), 0o644); err != nil {
		t.Fatalf("写文件失败: %v", err)
	}
	if err := core.TightenPerm(path, core.SecretPerm); err != nil {
		t.Fatalf("收紧权限失败: %v", err)
	}
	info, err := os.Stat(path)
	if err != nil {
		t.Fatalf("stat 失败: %v", err)
	}
	if got := info.Mode().Perm(); got != core.SecretPerm {
		t.Fatalf("权限 = %o，想要 %o", got, core.SecretPerm)
	}
}

// CheckPerm 只在权限位恰好相等时通过；路径不存在也算错。
func TestCheckPerm(t *testing.T) {
	t.Parallel()

	dir := t.TempDir()
	path := filepath.Join(dir, "data")
	if err := os.Mkdir(path, 0o755); err != nil {
		t.Fatalf("准备目录失败: %v", err)
	}
	if err := core.CheckPerm(path, core.DataDirPerm); err == nil {
		t.Error("权限不对时 CheckPerm 应当报错")
	}
	if err := os.Chmod(path, core.DataDirPerm); err != nil {
		t.Fatalf("chmod 失败: %v", err)
	}
	if err := core.CheckPerm(path, core.DataDirPerm); err != nil {
		t.Errorf("权限正确时 CheckPerm 报错: %v", err)
	}
	if err := core.CheckPerm(filepath.Join(dir, "absent"), core.DataDirPerm); err == nil {
		t.Error("路径不存在时 CheckPerm 应当报错")
	}
}
