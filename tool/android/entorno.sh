# Entorno de compilacion Android en el servidor (todo bajo /data1: `/` es pequeno).
# Uso: source tool/android/entorno.sh
T=/data1/mrp3po/tools
export JAVA_HOME=$T/jdk-17
export ANDROID_HOME=$T/android-sdk ANDROID_SDK_ROOT=$T/android-sdk
export ANDROID_NDK_HOME=$ANDROID_HOME/ndk/28.2.13676358
export RUSTUP_HOME=$T/rustup CARGO_HOME=$T/cargo
export GRADLE_USER_HOME=$T/gradle ANDROID_USER_HOME=$T/android-user
export PUB_CACHE=$T/pub-cache TMPDIR=$T/tmp
mkdir -p "$GRADLE_USER_HOME" "$ANDROID_USER_HOME" "$TMPDIR"
export PATH=$T/flutter-3.44.6/bin:$JAVA_HOME/bin:$CARGO_HOME/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$PATH
