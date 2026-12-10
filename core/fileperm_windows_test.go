//go:build windows

package core_test

import (
	"os"
	"path/filepath"
	"testing"

	"mine-skin/core"
)

// Windows 没有 POSIX 权限位：TightenPerm 是空操作，CheckPerm 只要求路径存在。
func TestPermIsExistenceCheckOnWindows(t *testing.T) {
	dir := t.TempDir()
	if err := core.TightenPerm(dir, core.DataDirPerm); err != nil {
		t.Fatalf("TightenPerm() 报错: %v", err)
	}
	if err := core.CheckPerm(dir, core.DataDirPerm); err != nil {
		t.Errorf("存在的目录应当通过 CheckPerm: %v", err)
	}

	file := filepath.Join(dir, "secret")
	if err := os.WriteFile(file, []byte("x"), 0o644); err != nil {
		t.Fatalf("准备文件失败: %v", err)
	}
	if err := core.TightenPerm(file, core.SecretPerm); err != nil {
		t.Fatalf("TightenPerm() 报错: %v", err)
	}
	if err := core.CheckPerm(file, core.SecretPerm); err != nil {
		t.Errorf("存在的文件应当通过 CheckPerm: %v", err)
	}
	if err := core.CheckPerm(filepath.Join(dir, "absent"), core.DataDirPerm); err == nil {
		t.Error("路径不存在时 CheckPerm 应当报错")
	}
}
