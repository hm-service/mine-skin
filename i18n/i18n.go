// Package i18n 是后端文案表：站点 API 里所有用户可见的文案都从这里取。
//
// 默认与源语言都是**简体中文**；英文是一份并列的语言文件。Yggdrasil 那套错误文案由规范定死
// （英文），不走这里。语言由请求的 Accept-Language 决定（见 api.WithLanguage），选择不落库、不跟账号。
package i18n

import (
	"embed"
	"encoding/json"
	"fmt"
	"strings"
)

// 语言文件随二进制一起发布：键是点号分层的符号名，值是带 {0}、{1}… 位置占位符的模板。
//
//go:embed *.lang
var files embed.FS

type Lang string

const (
	ZhHans Lang = "zh-Hans"
	En     Lang = "en"
)

// Default 是认不出请求语言时的兜底（也是源语言）。
const Default = ZhHans

// Key 包起来的参数表示「这个参数本身也是一个文案键」，渲染时先翻译它。
type Key string

// langFiles 把语言标识对到 ./i18n 下的语言文件。
var langFiles = map[Lang]string{ZhHans: "zh-cn.lang", En: "en-us.lang"}

// catalogs 是各语言的文案表。文件读不出来或不是合法 JSON 就直接 panic：
// 那是打包问题，进程不该带着半套文案起来。
var catalogs = load()

func load() map[Lang]map[string]string {
	loaded := make(map[Lang]map[string]string, len(langFiles))
	for lang, name := range langFiles {
		body, err := files.ReadFile(name)
		if err != nil {
			panic(fmt.Sprintf("read language file %s: %v", name, err))
		}
		catalog := map[string]string{}
		if err := json.Unmarshal(body, &catalog); err != nil {
			panic(fmt.Sprintf("parse language file %s: %v", name, err))
		}
		loaded[lang] = catalog
	}
	return loaded
}

// Parse 从 Accept-Language 里挑一档支持的语言：按出现顺序找第一个认得出来的，
// 一个都不认得就用默认（也是源语言）。
func Parse(header string) Lang {
	for part := range strings.SplitSeq(header, ",") {
		tag := strings.TrimSpace(strings.SplitN(part, ";", 2)[0])
		if tag == "" {
			continue
		}
		switch lower := strings.ToLower(tag); {
		case strings.HasPrefix(lower, "en"):
			return En
		case strings.HasPrefix(lower, "zh"):
			return ZhHans
		}
	}
	return Default
}

// Supported 返回支持的语言（按偏好顺序，第一档是源语言）。
func Supported() []Lang { return []Lang{ZhHans, En} }

func Normalize(value string) Lang {
	switch lower := strings.ToLower(strings.TrimSpace(value)); {
	case strings.HasPrefix(lower, "en"):
		return En
	case strings.HasPrefix(lower, "zh"):
		return ZhHans
	default:
		return Default
	}
}

func Has(key string) bool {
	_, ok := catalogs[Default][key]
	return ok
}

func Keys() []string {
	keys := make([]string, 0, len(catalogs[Default]))
	for key := range catalogs[Default] {
		keys = append(keys, key)
	}
	return keys
}

// T 取文案并按位置填占位符（{0}、{1}…）。键不在表里就原样返回键（便于一眼看出漏配）。
// 参数里包了 Key 的会先按同一语言翻译一遍。
func T(lang Lang, key string, args ...any) string {
	template, ok := catalogs[Normalize(string(lang))][key]
	if !ok {
		return key
	}
	if len(args) == 0 {
		return template
	}
	resolved := make([]any, len(args))
	for index, arg := range args {
		if nested, ok := arg.(Key); ok {
			resolved[index] = T(lang, string(nested))
			continue
		}
		resolved[index] = arg
	}
	for index, arg := range resolved {
		template = strings.ReplaceAll(template, fmt.Sprintf("{%d}", index), fmt.Sprint(arg))
	}
	return template
}
