# 本机 Flutter / Android 环境与国内镜像（source 后执行 flutter 命令）
export PATH="$HOME/.local/share/flutter/bin:$PATH"
export PUB_CACHE="$HOME/.pub-cache"

# 国内镜像优先（pub.flutter-io.cn 实测 ~30ms，pub.dev ~2s）
export PUB_HOSTED_URL="https://pub.flutter-io.cn"
export FLUTTER_STORAGE_BASE_URL="https://storage.flutter-io.cn"

export ANDROID_HOME="$HOME/.local/share/android-sdk"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export GRADLE_USER_HOME="$HOME/.gradle"

# Gradle / Maven 国内镜像（阿里云），加快首次构建
export GRADLE_OPTS="-Dorg.gradle.internal.http.connectionTimeout=60000 -Dorg.gradle.internal.http.socketTimeout=60000"
