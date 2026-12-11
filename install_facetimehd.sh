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
msg "Шаг 1: Создание рабочего каталога AppleFirmware..."
mkdir -p AppleFirmware
cd AppleFirmware || err "Не удалось перейти в каталог AppleFirmware"

msg "Шаг 2: Установка необходимых утилит (curl, xz, gcpio)..."
# gcpio — это GNU cpio, он нужен для формата odc
$SUDO pkg_add -I curl xz gcpio >/dev/null 2>&1 || true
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
