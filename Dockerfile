# 运行时基础镜像：默认 gcr.io 的 distroless static；国内构建可改用镜像代理：
#   --build-arg RUNTIME_IMAGE=m.daocloud.io/gcr.io/distroless/static-debian13
ARG RUNTIME_IMAGE=gcr.io/distroless/static-debian13

# ==========================================
# 第一阶段：构建前端
# ==========================================
FROM --platform=$BUILDPLATFORM node:26.15.0-alpine AS frontend

# 版本在模板生成时注入
RUN npm install -g pnpm@12.28.0

WORKDIR /build/frontend

COPY frontend/package.json frontend/pnpm-lock.yaml ./
RUN pnpm install --frozen-lockfile

COPY frontend/ ./
RUN pnpm build

# ==========================================
# 第二阶段：构建 Go 二进制
# ==========================================
FROM --platform=$BUILDPLATFORM golang:1.27.5-alpine AS builder

ARG TARGETOS
ARG TARGETARCH
# 构建时注入的版本号，镜像启动日志与根元数据里可见；不传时是 dev
ARG VERSION=dev

# CGO_ENABLED=0：纯静态链接，运行时不需要 libc
ENV CGO_ENABLED=0

# Go 模块代理：默认走国内镜像（海外构建可用 --build-arg GOPROXY=https://proxy.golang.org,direct 覆盖）
ARG GOPROXY=https://goproxy.cn,direct
ENV GOPROXY=${GOPROXY}

WORKDIR /build

COPY go.* ./
RUN go mod download

COPY . .
COPY --from=frontend /build/frontend/dist ./frontend/dist

# distroless 没有 shell：数据目录只能在构建期建好，属主交给运行用户 1000:1000
RUN mkdir -p /out/data && chown 1000:1000 /out/data && chmod 700 /out/data

# -ldflags="-w -s"：移除调试信息与符号表，明显减小二进制
# -trimpath 从编译后的可执行文件中移除所有本地文件系统路径，以生成可复现的构建结果
RUN GOOS=${TARGETOS} GOARCH=${TARGETARCH} \
    go build -ldflags="-w -s -X main.version=${VERSION}" -trimpath -o app.bin .

# ==========================================
# 第三阶段：运行
# ==========================================
# Go 静态二进制不需要 libc：用 distroless static（无 shell、无包管理器，自带
# ca-certificates 与 tzdata），运行时不再是 root。
FROM ${RUNTIME_IMAGE}

# distroless 不能 RUN mkdir：镜像里的 /data 由构建阶段建好并 chown 给 1000:1000；
# 挂载的持久卷（k8s PVC）需要 fsGroup 或事先 chown 成同一属主，否则应用无法写入。
COPY --from=builder --chown=1000:1000 /out/data /data

# 运行时只有这一个二进制：前端产物已经 go:embed 进去，frontend/ 整个不进最终镜像
COPY --from=builder /build/app.bin /app.bin

USER 1000:1000
VOLUME ["/data"]
EXPOSE 8080

ENTRYPOINT ["/app.bin"]
