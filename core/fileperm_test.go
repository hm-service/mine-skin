package core_test

import (
	"io/fs"
	"path/filepath"
	"testing"

	"mine-skin/core"
)

// 收紧权限时路径不存在不算错：启动时的收紧只对已经存在的文件负责。
func TestTightenPermMissingPathIsFine(t *testing.T) {
	t.Parallel()

	if err := core.TightenPerm(filepath.Join(t.TempDir(), "不存在"), fs.FileMode(0o600)); err != nil {
		t.Fatalf("路径不存在不该报错: %v", err)
	}
}
