#!/bin/sh
#
# install_facetimehd.sh
#
# Извлекает и устанавливает прошивку FaceTime HD (версия 1.43.0)
# из OS X 10.11.5 на OpenBSD 8.0.
#
# Требует прав root (или настроенного doas) для установки пакетов
# и копирования в /etc/firmware.
#
# Запуск:
#   sh install_facetimehd.sh
# или
#   doas sh install_facetimehd.sh

set -e

# --- Функции для вывода сообщений -------------------------------------
msg() {
    echo "==> $*"
}

msg2() {
    echo "  --> $*"
}

err() {
    echo "ОШИБКА: $*" >&2
    exit 1
}

# --- Проверка прав ----------------------------------------------------
if [ "$(id -u)" -eq 0 ]; then
    SUDO=""
else
    SUDO="doas"
fi

# --- Параметры --------------------------------------------------------
URL='https://updates.cdn-apple.com/2019/cert/041-88431-20191011-e7ee7d98-2878-4cd9-bc0a-d98b3a1e24b1/OSXUpd10.11.5.dmg'
RANGE='204909802-207733123'

DRV_PATH='./System/Library/Extensions/AppleCameraInterface.kext/Contents/MacOS/AppleCameraInterface'
DRV_HASH='f56e68a880b65767335071531a1c75f3cfd4958adc6d871adf8dbf3b788e8ee1'

FW_OFFSET=81920
FW_SIZE=603715
FW_HASH='e3e6034a67dfdaa27672dd547698bbc5b33f47f1fc7f5572a2fb68ea09d32d3d'

INSTALL_DIR='/etc/firmware/facetimehd'

# --- Начало работы ----------------------------------------------------
echo ""
msg "Шаг 1: Создание рабочего каталога MyFirmware..."
mkdir -p MyFirmware
cd MyFirmware || err "Не удалось перейти в каталог MyFirmware"

msg "Шаг 2: Установка необходимых утилит (curl, xz, gcpio, 7zip, unrar)..."
# gcpio — это GNU cpio, он нужен для формата odc
$SUDO pkg_add -I curl xz gcpio 7zip unrar >/dev/null 2>&1 || true
msg2 "Утилиты установлены (или уже были установлены)."

msg "Шаг 3: Скачивание нужного диапазона из DMG и распаковка драйвера..."
msg2 "Это может занять некоторое время..."
# Ошибка xzcat 'Unexpected end of input' ожидаема, так как диапазон
# обрезает конец xz-потока. gcpio успевает извлечь драйвер до этого.
curl -k -s -S -L -f --retry 3 --retry-delay 2 --http1.1 -N \
  -r "$RANGE" \
  "$URL" \
  | xzcat -q 2>/dev/null \
  | gcpio --format odc -i -d "$DRV_PATH" || true

msg "Шаг 4: Проверка, что драйвер извлечён..."
if [ ! -f "$DRV_PATH" ]; then
    err "Драйвер не был извлечён. Сервер мог не отдать данные или изменился URL."
fi
msg2 "Драйвер успешно извлечён."

msg "Шаг 5: Перенос драйвера в текущий каталог..."
mv "$DRV_PATH" AppleCameraInterface
rm -rf System

msg "Шаг 6: Проверка контрольной суммы драйвера..."
ACTUAL_DRV_HASH=$(sha256 -r AppleCameraInterface | awk '{print $1}')
if [ "$ACTUAL_DRV_HASH" != "$DRV_HASH" ]; then
    err "Хеш драйвера не совпадает!
    Ожидался: $DRV_HASH
    Получен:  $ACTUAL_DRV_HASH"
fi
msg2 "Хеш драйвера совпадает."

msg "Шаг 7: Извлечение прошивки из драйвера..."
# Прошивка лежит по смещению 81920, длина 603715 байт, сжата gzip
dd if=AppleCameraInterface of=firmware.bin.tmp bs=1 skip=$FW_OFFSET count=$FW_SIZE 2>/dev/null
zcat firmware.bin.tmp > firmware.bin
rm -f firmware.bin.tmp

msg "Шаг 8: Проверка контрольной суммы прошивки..."
ACTUAL_FW_HASH=$(sha256 -r firmware.bin | awk '{print $1}')
if [ "$ACTUAL_FW_HASH" != "$FW_HASH" ]; then
    err "Хеш прошивки не совпадает!
    Ожидался: $FW_HASH
    Получен:  $ACTUAL_FW_HASH"
fi
msg2 "Хеш прошивки (версия 1.43.0) совпадает."

msg "Шаг 9: Установка прошивки в $INSTALL_DIR..."
$SUDO mkdir -p "$INSTALL_DIR"
$SUDO install -m 644 firmware.bin "$INSTALL_DIR/firmware.bin"

echo ""
msg "ГОТОВО! Прошивка успешно установлена в $INSTALL_DIR/firmware.bin"

#
# get_sensor_calibration_openbsd.sh
#
# Извлекает файлы калибровки сенсора FaceTime HD из пакета Boot Camp
# (Apple product 041-89042) и устанавливает их в систему.
#
# Адаптировано для OpenBSD 8.0 (использует 7zip, bsdtar и unrar).
#
# Требования: curl, 7zip, unrar. (bsdtar уже есть в базовой системе).
# Установка зависимостей в OpenBSD:
#   doas pkg_add curl 7zip unrar
#
# Запуск:
#   sh get_sensor_calibration_openbsd.sh
#
# Результат: 11 файлов *_01XX.dat в /etc/firmware/facetimehd/

# --- Параметры --------------------------------------------------------
URL='http://swcdn.apple.com/content/downloads/32/09/041-89042-A_XVZ2U8XKG2/06ub1qfep6wv3g8bb68smwt3ac25xyng83/BootCampESD.pkg'
EXPECTED_SIZE=409720220

FILES='
1222_01XX.dat:1887504:20076:39592ed4a6d7928d9d37cf88a702eae8
1571_01XX.dat:1937824:18652:083cf784ca19bf7d5698096eec636879
1575_01XX.dat:1956480:18652:52879badc1c6f7a400e2117d81e971c0
1671_01XX.dat:1836384:18044:d23b682fbae24b4358cbd39523c089fe
1674_01XX.dat:1800288:18044:6c6ec90f9f44f6641d99535c393253f0
1675_01XX.dat:1818336:18044:83b854f939205d583d4df7fc225366e5
1771_01XX.dat:1781248:19040:a1831db76ebd83e45a016f8c94039406
1871_01XX.dat:1743168:19040:017996a51c95c6e11bc62683ad1f356b
1874_01XX.dat:1762208:19040:3c3cdc590e628fe3d472472ca4d74357
8221_01XX.dat:1907584:30240:96b439d90e7e9db3db5958018f522ec7
9112_01XX.dat:1854432:33060:479ae9b2b7ab018d63843d777a3886d1
'

msg() { echo "==> $*"; }
err() { echo "ОШИБКА: $*" >&2; exit 1; }

# --- Шаг 1: Загрузка пакета -------------------------------------------
msg "Шаг 1: Скачивание BootCampESD.pkg (может занять время, ~410 МБ)..."
if [ ! -f BootCampESD.pkg ]; then
    curl -L -f --retry 3 -o BootCampESD.pkg "$URL" || err "Не удалось скачать пакет"
else
    msg "Файл BootCampESD.pkg уже существует, пропускаем скачивание."
fi

ACTUAL_SIZE=$(stat -f %z BootCampESD.pkg 2>/dev/null || wc -c < BootCampESD.pkg)
if [ "$ACTUAL_SIZE" -ne "$EXPECTED_SIZE" ]; then
    err "Размер скачанного файла ($ACTUAL_SIZE) не совпадает с ожидаемым ($EXPECTED_SIZE)."
fi
msg "Размер пакета корректен."

# --- Шаг 2: Распаковка ------------------------------------------------
msg "Шаг 2: Распаковка пакета..."

# 1. Извлекаем Payload из pkg (bsdtar умеет читать XAR)
if [ ! -f Payload ]; then
    bsdtar -xf BootCampESD.pkg Payload || err "Не удалось извлечь Payload"
fi
msg "  --> Payload готов."

# 2. Извлекаем WindowsSupport.dmg из Payload
if [ ! -f "Library/Application Support/BootCamp/WindowsSupport.dmg" ]; then
    bsdtar -xf Payload "Library/Application Support/BootCamp/WindowsSupport.dmg" || err "Не удалось извлечь WindowsSupport.dmg"
fi
msg "  --> WindowsSupport.dmg готов."

# 3. Извлекаем DMG с помощью 7z (7z автоматически распакует ISO внутри DMG)
msg "  --> Извлечение DMG с помощью 7z (это может занять время)..."
7z x -y "Library/Application Support/BootCamp/WindowsSupport.dmg" -o. >/dev/null || err "Не удалось извлечь DMG"

# 4. Проверяем наличие AppleCamera64.exe
EXE_PATH="BootCamp/Drivers/Apple/AppleCamera64.exe"
if [ ! -f "$EXE_PATH" ]; then
    if [ -f "0.iso" ]; then
        msg "  --> Извлечение AppleCamera64.exe из 0.iso..."
        7z x -y "0.iso" "$EXE_PATH" -o. >/dev/null || err "Не удалось извлечь AppleCamera64.exe из 0.iso"
    else
        err "Не удалось найти $EXE_PATH после распаковки DMG."
    fi
fi
msg "  --> AppleCamera64.exe найден."

# 5. Извлекаем AppleCamera.sys из exe с помощью unrar
msg "  --> Извлечение AppleCamera.sys из AppleCamera64.exe с помощью unrar..."
unrar x -o+ "$EXE_PATH" >/dev/null || err "Не удалось извлечь AppleCamera.sys с помощью unrar"

# Ищем sys-файл
SYS_FILE=$(find . -name "AppleCamera.sys" -type f | head -n 1)
if [ -z "$SYS_FILE" ]; then
    err "Файл AppleCamera.sys не найден после распаковки."
fi
msg "  --> AppleCamera.sys успешно извлечён: $SYS_FILE"

SYS_SIZE=$(stat -f %z "$SYS_FILE" 2>/dev/null || wc -c < "$SYS_FILE")
if [ "$SYS_SIZE" -ne 2006512 ]; then
    err "Размер AppleCamera.sys ($SYS_SIZE) не совпадает с ожидаемым (2006512)."
fi
msg "  --> Размер AppleCamera.sys корректен."

# --- Шаг 3: Извлечение .dat файлов ------------------------------------
msg "Шаг 3: Извлечение файлов калибровки сенсора..."

for entry in $FILES; do
    [ -z "$entry" ] && continue

    OLDIFS=$IFS
    IFS=':'
    set -- $entry
    IFS=$OLDIFS
    
    name=$1
    offset=$2
    size=$3
    expected_md5=$4

    msg "  -> $name (offset=$offset, size=$size)"
    dd bs=1 skip="$offset" count="$size" if="$SYS_FILE" of="$name" 2>/dev/null

    ACTUAL_MD5=$(md5 -r "$name" | awk '{print $1}')
    if [ "$ACTUAL_MD5" != "$expected_md5" ]; then
        err "Несовпадение MD5 для $name: ожидался $expected_md5, получен $ACTUAL_MD5"
    fi
done

msg "Все 11 файлов успешно извлечены и проверены."

# --- Шаг 4: Копирование в каталог прошивки ----------------------------
msg "Копирую файлы *_01XX.dat в каталог прошивки:"

# Проверяем, запущен ли скрипт от root (чтобы doas не ругался)
if [ "$(id -u)" -eq 0 ]; then
    mkdir -p /etc/firmware/facetimehd
    install -m 644 *_01XX.dat /etc/firmware/facetimehd/
else
    doas mkdir -p /etc/firmware/facetimehd
    doas install -m 644 *_01XX.dat /etc/firmware/facetimehd/
fi

msg "ГОТОВО. Файлы калибровки успешно установлены в /etc/firmware/facetimehd/"
echo ""
msg "ГОТОВО! Прошивка успешно установлена в $INSTALL_DIR/firmware.bin"
