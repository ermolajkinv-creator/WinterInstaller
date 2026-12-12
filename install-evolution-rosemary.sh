#!/usr/bin/env bash
# Linux, Android platform-tools. Evolution X 11.7 GApps for Redmi Note 10S only.
# Maintainer release: https://t.me/Aarchivee404/507
set -Eeuo pipefail
umask 077

name='EvolutionX-16.0-20260503-rosemary-11.7-Unofficial.zip'
release="https://github.com/ermolajkinv-creator/WinterInstaller/releases/download/evo-11.7-rosemary-20260503"
rom_hash='c4c7305239a302b83ee9b1cbed5393645ca5c26183d9678516f3264c7ced0684'
rom_size=2674990426
expected_build=1777774693
expected_boot_hash=53092ff39d8e98f9d779edec30ec2aad99d087ade15d5bb88a12d252d0635fac
work="${XDG_CACHE_HOME:-$HOME/.cache}/evolution-rosemary-11.7"
boot_image="$work/EvolutionX-11.7-rosemary-original-boot.img"
mode=install
rom=''
serial=''
slot=''
bootloader_product=''

say() { printf '%s\n' "$*"; }
die() { printf '\n%s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null || die "Нужна команда $1. Установи её и запусти скрипт повторно."; }
confirm() {
    local token=$1 message=$2 answer
    printf '\n%s\nДля продолжения введи %s: ' "$message" "$token" >&2
    read -r answer || die 'Ввод завершён. Остановлено.'
    [[ $answer == "$token" ]] || die 'Отменено.'
}
usage() {
    cat <<'HELP'
Redmi Note 10S, Evolution X 11.7 GApps, Linux. Запускай через bash без sudo.
  bash install-evolution-rosemary.sh             установить ROM, затем выбрать Magisk
  bash install-evolution-rosemary.sh --check     проверить загрузчик в fastboot и вернуться в Android
  bash install-evolution-rosemary.sh --prepare   скачать и проверить файлы без телефона
  bash install-evolution-rosemary.sh --magisk    только Magisk на уже загруженной Evolution X 11.7
Установщик откроет файлы релиза GitHub в Firefox и проверит SHA-256.
К любому режиму можно добавить --zip "/путь/к/уже скачанной прошивке.zip".
Для работы с телефоном включи отладку по USB и подтверди ключ ноутбука на экране.
При чистой установке ROM будут удалены приложения, файлы и настройки телефона.
HELP
}
while (($#)); do
    case $1 in
        --help|-h) usage; exit 0 ;;
        --prepare|--magisk|--check) [[ $mode == install ]] || die 'Выбери один режим.'; mode=${1#--}; shift ;;
        --zip) (($# >= 2)) || die 'После --zip нужен путь к ZIP.'; rom=$2; [[ -f $rom ]] || die "Нет файла: $rom"; shift 2 ;;
        *) usage >&2; exit 2 ;;
    esac
done

verify_zip() {
    local file=$1
    [[ -f $file && $(stat -c %s -- "$file") == "$rom_size" ]] || return 1
    local actual
    actual=$(sha256sum < "$file") || return 1
    [[ ${actual%% *} == "$rom_hash" ]]
}

downloads_dir() {
    local folder=''
    if command -v xdg-user-dir >/dev/null; then folder=$(xdg-user-dir DOWNLOAD) || folder=''; fi
    printf '%s\n' "${folder:-$HOME/Downloads}"
}

firefox_files() {
    python3 - "$1" "$2" "$release" "$(downloads_dir)" "$work" "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")" "$name" "$rom_hash" <<'PY'
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

mode, target_name, release, downloads, cache, script_dir, rom_name, rom_hash = sys.argv[1:]
target = Path(target_name)
search = list(dict.fromkeys(Path(p).resolve() for p in (downloads, script_dir, Path.cwd(), cache)))
magisk_hash = "89cefac0a318afa39fb3880c45c87b036c05bc1ebf02a7a715b7f8d7c26ac6e7"
if mode == "rom":
    assets = {
        rom_name + ".part1": (1610612736, "8dcd626238f8a3f2e3b8cde2cbea03594ca2e63fc06624df81daa3ea7ae0d286"),
        rom_name + ".part2": (1064377690, "9d38e8e859e44c0ec268a3b8e5895369867e3c2af9a903578645dafc2ee533ff"),
    }
    final_hash = rom_hash
else:
    assets = {"Magisk-v31.1.apk": (10679283, magisk_hash)}
    final_hash = magisk_hash

def blocks(path, size):
    with path.open("rb") as source:
        while size:
            block = source.read(min(size, 4 * 1024 * 1024))
            if not block:
                raise ValueError(f"Файл изменился во время чтения: {path}")
            size -= len(block)
            yield block

def matches(path, size, expected):
    digest = hashlib.sha256()
    for block in blocks(path, size):
        digest.update(block)
    return digest.hexdigest() == expected

# Firefox may append "(1)" before or after the last extension.
patterns = {}
for name in assets:
    file = Path(name)
    numbered = r"(?: ?\(\d+\))?"
    patterns[name] = re.compile(re.escape(file.stem) + numbered + re.escape(file.suffix) + numbered)

def locate(name, checked):
    size, expected = assets[name]
    downloading = False
    bad = []
    for folder in search:
        for path in folder.glob(Path(name).stem + "*"):
            filename = path.name
            if filename.endswith(".part"):
                if patterns[name].fullmatch(filename[:-5]):
                    downloading = True
                continue
            if not patterns[name].fullmatch(filename):
                continue
            try:
                info = path.stat()
                if not path.is_file() or info.st_size != size:
                    continue
                stamp = (path, info.st_ino, info.st_mtime_ns, info.st_size)
                if stamp not in checked:
                    if matches(path, size, expected):
                        return path, downloading, bad
                    checked.add(stamp)
                    bad.append(path)
            except FileNotFoundError:
                continue
    return None, downloading, bad

def open_firefox(urls):
    for program in ("firefox", "firefox-esr"):
        if shutil.which(program):
            command = [program]
            break
    else:
        if not shutil.which("flatpak") or subprocess.run(
            ["flatpak", "info", "org.mozilla.firefox"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
        ).returncode:
            raise ValueError("Открой ссылки выше в Firefox, сохрани файлы и повтори запуск.")
        command = ["flatpak", "run", "org.mozilla.firefox"]
    for url in urls:
        command.extend(["--new-tab", url])
    return subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                            stderr=subprocess.DEVNULL, start_new_session=True)

def collect():
    sources = {}
    checked = set()
    launch = []
    # The old downloader committed a contiguous prefix. Its first complete
    # release part can be reused after checking that part's pinned digest.
    if mode == "rom":
        old = Path(cache) / (rom_name + ".part")
        first = next(iter(assets))
        size, expected = assets[first]
        if old.is_file() and old.stat().st_size >= size and matches(old, size, expected):
            sources[first] = old
            print("Первая часть уже есть в прежней загрузке и прошла проверку.", flush=True)
    for name in assets:
        if name in sources:
            continue
        path, pending, bad = locate(name, checked)
        if path:
            sources[name] = path
        elif not pending:
            launch.append(name)
        for path in bad:
            print(f"Пропускаю файл с другой SHA-256: {path}", flush=True)

    process = None
    if len(sources) < len(assets):
        print(f"Сохраняй файлы из Firefox в {downloads}.", flush=True)
        for name in assets.keys() - sources.keys():
            print(f"{release}/{name}", flush=True)
        print("Если Firefox спросит, выбери «Сохранить файл». Ожидаю завершения загрузки.", flush=True)
    if launch:
        process = open_firefox([f"{release}/{name}" for name in launch])

    deadline = time.monotonic() + 6 * 3600
    while len(sources) < len(assets):
        for name in assets.keys() - sources.keys():
            path, pending, bad = locate(name, checked)
            if path:
                sources[name] = path
                print(f"SHA-256 совпала: {path.name}", flush=True)
            elif bad and not pending:
                raise ValueError(f"SHA-256 не совпадает: {bad[0]}. Скачай этот файл заново и повтори запуск.")
        if len(sources) == len(assets):
            break
        if process and process.poll() not in (None, 0):
            raise ValueError("Firefox не открыл загрузку. Открой ссылки вручную, сохрани файлы и повтори запуск.")
        if time.monotonic() >= deadline:
            raise ValueError("Время ожидания истекло. Закончи загрузку в Firefox и запусти скрипт повторно.")
        time.sleep(2)
    return sources

try:
    sources = collect()
    temp = None
    try:
        combined = hashlib.sha256()
        with tempfile.NamedTemporaryFile(dir=target.parent, prefix=target.name + ".", delete=False) as out:
            temp = Path(out.name)
            for name, (size, expected) in assets.items():
                digest = hashlib.sha256()
                for block in blocks(sources[name], size):
                    digest.update(block)
                    combined.update(block)
                    out.write(block)
                if digest.hexdigest() != expected:
                    raise ValueError(f"Файл изменился: {sources[name]}")
        if combined.hexdigest() != final_hash:
            raise ValueError("Итоговая SHA-256 не совпадает.")
        os.replace(temp, target)
    finally:
        if temp is not None and temp.exists():
            temp.unlink()
except (OSError, ValueError) as error:
    sys.exit(str(error))
except KeyboardInterrupt:
    sys.exit(130)
PY
}

prepare_rom() {
    local src downloads
    downloads=$(downloads_dir)
    if [[ -n $rom ]]; then
        say "Проверяю размер и SHA-256: $rom"
        verify_zip "$rom" || die 'Размер или SHA-256 отличаются от проверенной сборки. Запись отменена.'
    else
        for src in "$work/$name" "$downloads/$name" "$PWD/$name" "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")/$name" "$work/$name.part"; do
            if verify_zip "$src"; then rom=$src; break; fi
        done
        if [[ -z $rom ]]; then
            rom="$work/$name"
            firefox_files rom "$rom" || die 'Подготовка ZIP не завершена. Файлы в папке загрузок сохранены.'
        fi
    fi
    rom=$(realpath -- "$rom")
    extract_boot
    say "Проверен ROM. Исходный boot для возврата после Magisk: $boot_image"
}

phone() { adb -s "$serial" "$@"; }
prop() { phone shell getprop "$1" | tr -d '\r'; }
attach() {
    local found state
    found=$(adb -d get-serialno) || die 'Подключи один Redmi по USB, включи отладку и подтверди ключ ноутбука. Проверь adb devices -l.'
    [[ -n $found && $found != unknown && $found != *$'\n'* ]] || die 'Не удалось однозначно определить USB-телефон.'
    if [[ -n $serial && $serial != "$found" ]]; then die 'По USB появился другой телефон. Остановлено.'; fi
    serial=$found
    state=$(phone get-state 2>/dev/null || true)
    [[ $state == device ]] || die "Нужен разблокированный экран запущенного Android и разрешение отладки (сейчас: ${state:-offline})."
    [[ $(prop sys.boot_completed) == 1 ]] || die 'Дождись полной загрузки Android и запусти скрипт снова.'
}

identify() {
    local key code suffix matched=no
    for key in ro.product.device ro.product.vendor.device ro.product.odm.device ro.product.system.device ro.product.bootimage.device; do
        code=$(prop "$key")
        case "$code" in rosemary|maltose) matched=yes; break ;; esac
    done
    [[ $matched == yes ]] || die 'Этот Android не сообщает код rosemary/maltose. Подключи только свой Redmi Note 10S.'
    suffix=$(prop ro.boot.slot_suffix)
    case "$suffix" in _a|_b) slot=${suffix#_} ;; *) die "Неизвестный активный слот: $suffix" ;; esac
    printf 'Телефон: %s (%s), активный слот %s.\n' "$code" "$serial" "$slot"
}

is_evo() {
    # This ROM publishes a spoofed Pixel fingerprint; that value alone is not unique.
    local value key version stamp=no
    for key in ro.build.date.utc ro.system.build.date.utc ro.bootimage.build.date.utc ro.build.version.incremental ro.system.build.version.incremental; do
        value=$(prop "$key") || return 1
        if [[ $value == "$expected_build" ]]; then stamp=yes; break; fi
    done
    [[ $stamp == yes ]] || return 1
    for key in ro.evolution.version ro.evolution.display.version ro.build.display.id ro.build.flavor ro.system.build.flavor ro.evolution.build.version; do
        version=$(prop "$key") || return 1
        case "${version,,}" in *evolution*|11.7|11.7-*) return 0 ;; esac
    done
    # Fallback for builds that expose only the OTA's published system fingerprint.
    for key in ro.system.build.fingerprint ro.build.fingerprint; do
        [[ $(prop "$key") != 'google/blazer_beta/blazer:17/CP21.260330.008/15199860:user/release-keys' ]] || return 0
    done
    return 1
}
verify_evo() {
    attach
    identify
    is_evo || die 'Сборка запущенного Android отличается от проверенной Evolution X 11.7 от 03.05.2026. Magisk/boot записываться не будут.'
}

fastboot_var() {
    local key=$1 out
    out=$(timeout 8 fastboot -s "$serial" getvar "$key" 2>&1) || {
        # Only an explicitly unsupported variable permits the OEM fallback.
        if [[ $out == *FAILED* ]] && grep -Eiq 'unknown|unsupported|not supported|not (found|exist)|unrecognized|variable not' <<< "$out"; then return 2; fi
        return 1
    }
    printf '%s\n' "$out" | tr -d '\r' | awk -v key="$key:" '
        { sub(/^\(bootloader\)[[:space:]]*/, "") }
        $1 == key { count++; if (NF == 2) value=$2; else if (NF == 1) empty++; else bad=1 }
        END { if (count != 1 || bad) exit 1; if (empty) exit 2; print value }'
}


bootloader_unlock_state() {
    local state info rc
    if state=$(fastboot_var unlocked); then
        case "${state,,}" in
            yes|true|1) printf 'unlocked\n' ;;
            no|false|0) printf 'locked\n' ;;
            *) return 1 ;;
        esac
        return 0
    else
        rc=$?
        (( rc == 2 )) || return 1
    fi
    info=$(timeout 8 fastboot -s "$serial" oem device-info 2>&1) || return 1
    printf '%s\n' "$info" | tr -d '\r' | awk '
        { line=tolower($0); sub(/^[[:space:]]*(\(bootloader\)[[:space:]]*)?/, "", line) }
        line ~ /^device unlocked:/ {
            count++; sub(/^device unlocked:[[:space:]]*/, "", line); sub(/[[:space:]]+$/, "", line); value=line
        }
        END {
            if (count != 1) exit 1
            if (value == "true" || value == "yes") print "unlocked"
            else if (value == "false" || value == "no") print "locked"
            else exit 1
        }'
}

check_in_bootloader() {
    local deadline userspace fbslot state
    say 'Проверяю состояние загрузчика. Redmi перезагрузится в fastboot.'
    phone reboot bootloader || die 'ADB не смог перезагрузить Redmi в fastboot.'
    deadline=$((SECONDS + 120))
    while ! timeout 5 fastboot devices | awk -v s="$serial" '$1 == s && $2 == "fastboot" { found=1 } END { exit !found }'; do
        (( SECONDS < deadline )) || die "Fastboot не видит подключённый Redmi ($serial). Запись не выполнялась."
        sleep 2
    done
    bootloader_product=$(fastboot_var product) || die 'Не удалось прочитать модель в fastboot.'
    case "$bootloader_product" in maltose|rosemary) ;; *) die "Другой продукт в fastboot: $bootloader_product." ;; esac
    if userspace=$(fastboot_var is-userspace); then
        [[ $userspace == no ]] || die 'Проверка требует режима загрузчика (bootloader fastboot).'
    else
        (( $? == 2 )) || die 'Не удалось проверить режим fastboot.'
    fi
    fbslot=$(fastboot_var current-slot) || die 'Не удалось прочитать активный слот в fastboot.'
    [[ $fbslot == "$slot" ]] || die "Слот изменился: Android $slot, fastboot $fbslot. Запись отменена."
    state=$(bootloader_unlock_state) || state=unknown
    if [[ $state != unlocked ]]; then
        if [[ $state == locked ]]; then say 'Fastboot подтвердил: загрузчик заблокирован.'
        else say 'Fastboot не вернул однозначный статус загрузчика.'; fi
        timeout 15 fastboot -s "$serial" reboot || die 'Для выхода из fastboot выбери Start или Reboot на Redmi.'
        die 'Установка остановлена. Телефону отправлена команда вернуться в Android.'
    fi
    say "Fastboot подтвердил: загрузчик разблокирован ($bootloader_product, слот $slot)."
}

wait_for_sideload() {
    local state deadline=$((SECONDS + 240))
    while ((SECONDS < deadline)); do
        state=$(phone get-state 2>/dev/null || true)
        [[ $state != sideload ]] || return 0
        sleep 2
    done
    die 'Recovery не открыл sideload для этого USB-устройства. ROM не отправлен. Вернись в System, чтобы начать заново.'
}

install_rom() {
    local source_date current_patch active target rc transcript
    local -a pipe_result
    attach
    identify
    if is_evo; then say 'Эта версия Evolution X уже запущена. Повторная установка ROM пропущена.'; return 0; fi
    current_patch=$(prop ro.build.version.security_patch)
    source_date=$(prop ro.build.date.utc)
    active=$slot
    if [[ $active == a ]]; then target=b; else target=a; fi
    printf 'Текущий патч безопасности: %s. Целевой: 2026-04-01. Ожидаемый целевой слот: %s.\n' "$current_patch" "$target"
    if [[ $current_patch > 2026-04-01 ]] || { [[ $source_date =~ ^[0-9]+$ ]] && ((10#$source_date > expected_build)); }; then
        say 'Целевая сборка старше. Если recovery отклонит понижение версии, остановись и сохрани текст ошибки. Данные не стирай.'
    fi
    confirm 'EVOLUTION' 'Чистая установка удалит данные Redmi, включая Download и настройки модулей. Сохрани важное на ноутбуке. Подтверждаешь установку проверенной Evolution X 11.7 GApps на указанный телефон?'
    check_in_bootloader
    say 'Переход в recovery. При неизвестной подписи или сообщении об ошибке выбери отмену и не форматируй данные.'
    timeout 15 fastboot -s "$serial" reboot recovery || die 'Переход в recovery не удался. ROM не отправлен.'
    say 'Открой Apply update → Apply from ADB, либо OrangeFox → ADB Sideload → свайп.'
    wait_for_sideload
    verify_zip "$rom" || die 'Локальный ROM изменился. Передача отменена; выйди из sideload через меню recovery.'
    say 'Передаю ROM. Во время записи оставь кабель подключённым. Recovery сообщит результат на телефоне.'
    transcript=$(mktemp -- "$work/sideload.XXXXXXXX.log")
    if phone sideload "$rom" 2>&1 | tee "$transcript"; then
        rc=0
    else
        pipe_result=("${PIPESTATUS[@]}")
        rc=${pipe_result[0]}
        ((pipe_result[1] == 0)) || die 'Не удалось сохранить вывод sideload. Проверь результат на экране recovery. Данные не стирай.'
    fi
    if ((rc == 1)) && grep -iq 'total xfer:' "$transcript"; then
        die "Recovery вернул отказ. Данные не стирай, слот не меняй. Покажи экран recovery. Вывод ADB: $transcript"
    fi
    if ((rc != 0)) && grep -Eiq 'unauthorized|no devices|device .* not found|cannot read|failed to stat|pre-KitKat sideload connection failed|device offline' "$transcript"; then
        die "ADB не смог передать пакет. Не стирай данные. Подробности: $transcript"
    fi
    if ((rc != 0)); then say "ADB вернул код $rc. Процент передачи сам по себе не подтверждает успех."; fi
    say 'Посмотри на экран recovery. При ошибке, отказе по подписи/версии или отсутствии явного результата остановись здесь. Не стирай данные и не меняй слот.'
    confirm 'OK' 'Введи OK только если recovery показало успешную установку (Successful или Install completed with status 0).'
    say 'Теперь чистая установка: в recovery выбери Factory reset → Format data/factory reset → Format data, или в OrangeFox: Wipe → Format Data → yes. Это сотрёт файлы на телефоне.'
    say 'После успешного форматирования выбери Reboot system now. Дождись рабочего стола Evolution X. Вручную переключать слот не требуется.'
}
extract_boot() {
    python3 - "$rom" "$boot_image" <<'PY'
import bz2
import hashlib
import lzma
import os
from pathlib import Path
import struct
import sys
import tempfile
import zipfile


MANIFEST_SHA256 = "346cf2ec257028192b781accd3f5f4c58a7d5127621cd73ca4175cedd637e128"
BOOT_SHA256 = "53092ff39d8e98f9d779edec30ec2aad99d087ade15d5bb88a12d252d0635fac"
BOOT_BYTES = 67108864


def check(ok, error):
    if not ok:
        raise ValueError(error)


def read_exact(reader, size):
    data = reader.read(size)
    check(len(data) == size, "Неожиданный конец OTA.")
    return data


# The manifest hash is checked before interpreting its protobuf fields.
def read_varint(data, pos):
    value = 0
    for shift in range(0, 70, 7):
        byte = data[pos]
        pos += 1
        value |= (byte & 127) << shift
        if byte < 128:
            return value, pos
    raise ValueError("Повреждён манифест OTA.")


def fields(data):
    pos = 0
    while pos < len(data):
        tag, pos = read_varint(data, pos)
        number, wire = divmod(tag, 8)
        value, pos = read_varint(data, pos)
        if wire == 2:
            end = pos + value
            value = data[pos:end]
            pos = end
        else:
            check(wire == 0, "Неизвестный тип поля манифеста.")
        yield number, value


def extract(source, destination):
    check(source.resolve() != destination.resolve(), "Архив и выходной файл совпадают.")
    with zipfile.ZipFile(source) as archive:
        metadata = dict(line.split("=", 1) for line in
                        archive.read("META-INF/com/android/metadata").decode().splitlines() if line)
        expected = {
            "ota-type": "AB",
            "post-build": "google/blazer_beta/blazer:17/CP21.260330.008/15199860:user/release-keys",
            "post-build-incremental": "1777774693",
            "post-timestamp": "1777774693",
            "pre-device": "rosemary,rosemary_p,secret,secretr,maltose",
        }
        check(all(metadata.get(k) == v for k, v in expected.items()), "Метаданные другого OTA.")
        payload_info = archive.getinfo("payload.bin")
        check(payload_info.compress_type == zipfile.ZIP_STORED, "Неожиданный формат payload.bin.")
        with archive.open(payload_info) as payload:
            header = struct.unpack(">4sQQI", read_exact(payload, 24))
            check(header == (b"CrAU", 2, 172822, 523), "Это другой payload.bin.")
            manifest = read_exact(payload, header[2])
            check(hashlib.sha256(manifest).hexdigest() == MANIFEST_SHA256, "Хеш манифеста не совпал.")
            data_start = payload.tell() + header[3]
            manifest_fields = list(fields(manifest))
            block_size = dict(manifest_fields).get(3, 4096)
            boot = next(value for key, value in manifest_fields
                        if key == 13 and dict(fields(value))[1] == b"boot")
            partition = list(fields(boot))
            new_info = dict(fields(dict(partition)[7]))
            check(new_info[1] == BOOT_BYTES and new_info[2].hex() == BOOT_SHA256,
                  "Манифест содержит другой boot.img.")

            temporary = None
            try:
                with tempfile.NamedTemporaryFile(dir=destination.parent, prefix=".evo-boot-",
                                                 delete=False) as output:
                    temporary = Path(output.name)
                    digest = hashlib.sha256()
                    for key, raw in partition:
                        if key != 8:
                            continue
                        op = dict(fields(raw))
                        extent = dict(fields(op[6]))
                        offset = extent.get(1, 0) * block_size
                        length = extent[2] * block_size
                        check(offset == output.tell(), "Неверная последовательность блоков boot.")
                        payload.seek(data_start + op.get(2, 0))
                        chunk = read_exact(payload, op[3])
                        check(hashlib.sha256(chunk).digest() == op[8], "Повреждён блок boot.")
                        if op[1] == 1:
                            chunk = bz2.decompress(chunk)
                        elif op[1] == 8:
                            chunk = lzma.decompress(chunk)
                        else:
                            check(op[1] == 0, "Неизвестная операция обновления boot.")
                        check(len(chunk) == length, "Неверная длина блока boot.")
                        if offset == 0:
                            check(chunk.startswith(b"ANDROID!"), "Не найден заголовок Android boot image.")
                        output.write(chunk)
                        digest.update(chunk)
                    check(output.tell() == BOOT_BYTES and digest.hexdigest() == BOOT_SHA256,
                          "Хеш извлечённого boot.img не совпал.")
                    output.flush()
                    os.fsync(output.fileno())
                os.replace(temporary, destination)
            finally:
                if temporary is not None:
                    temporary.unlink(missing_ok=True)
    print(f"Исходный boot.img проверен: {destination} (SHA-256 {BOOT_SHA256})")


try:
    extract(Path(sys.argv[1]), Path(sys.argv[2]))
except (OSError, ValueError, zipfile.BadZipFile, KeyError, EOFError, lzma.LZMAError) as error:
    sys.exit(f"Не удалось извлечь boot.img: {error}")
PY
}
# Optional phase for an already booted Evolution X 11.7 rosemary installation.
# The caller supplies work, serial, slot, a boot_image verified against the ROM,
# and the helpers need, die, say, phone, prop, verify_evo and confirm.

evo_magisk_inventory() {
    # Query the stat tuple as well as the name to support Magisk's fixed-name option.
    phone shell 'for img in /sdcard/Download/magisk_patched*.img; do
        [ ! -f "$img" ] || stat -c "%Y %i %s %n" "$img" || exit 1
    done' | tr -d '\r'
}

evo_magisk_new_image() {
    local before=$1 after=$2 line name
    local -a candidates=()
    local pattern='^[0-9]+ [0-9]+ [1-9][0-9]* (/sdcard/Download/magisk_patched[-0-9A-Za-z_]*( \([0-9]+\))?\.img)$'
    while IFS= read -r line; do
        [[ $line =~ $pattern ]] || continue
        name=${BASH_REMATCH[1]}
        if ! grep -Fxq -- "$line" "$before"; then candidates+=("$name"); fi
    done < "$after"
    (("${#candidates[@]}" == 1)) || return 1
    printf '%s\n' "${candidates[0]}"
}

evo_magisk_verify_patch() (
    local stage=$1
    local apk="$stage/Magisk-v31.1.apk" original="$stage/original-boot.img" patched="$stage/patched-boot.img"
    local tool="$stage/magiskboot" source_sha ramdisk_state=0
    local host_abi
    case "$(uname -m)" in
        x86_64) host_abi=x86_64 ;;
        aarch64|arm64) host_abi=arm64-v8a ;;
        *) die "Для проверки этим скриптом нужен Linux x86_64 или aarch64." ;;
    esac
    unzip -p "$apk" "lib/$host_abi/libmagiskboot.so" > "$tool" || die "Не удалось извлечь magiskboot."
    chmod 700 "$tool" || die "Не удалось разрешить запуск magiskboot."
    mkdir "$stage/original" "$stage/patched" || die "Не удалось создать каталог проверки."
    cd "$stage/original" || die "Нет каталога для распаковки boot."
    "$tool" unpack "$original" > unpack.log 2>&1 || die "Не удалось проверить исходный boot. Подробности в $PWD/unpack.log."
    [[ -s ramdisk.cpio && -s kernel ]] && "$tool" cpio ramdisk.cpio test || die "Исходный boot не содержит чистого ramdisk и ядра."
    cd "$stage/patched" || die "Нет каталога для проверки патча."
    "$tool" unpack "$patched" > unpack.log 2>&1 || die "Magisk вернул нечитаемый boot. Подробности в $PWD/unpack.log."
    [[ -s ramdisk.cpio && -s kernel ]] || die "Не найден ramdisk или ядро результата."
    "$tool" cpio ramdisk.cpio test || ramdisk_state=$?
    [[ $ramdisk_state == 1 ]] || die "Ramdisk результата не распознан как Magisk."
    "$tool" cpio ramdisk.cpio 'extract .backup/.magisk source.conf' 'extract init patched-init' || die "Нет данных для проверки Magisk."
    chmod u+r source.conf patched-init || die "Не удалось прочитать данные ramdisk."
    source_sha=$(sha1sum < "$original") || die "Не удалось вычислить SHA-1 исходного boot."
    source_sha=${source_sha%% *}
    grep -Fxq -- "SHA1=$source_sha" source.conf || die "Этот образ создан из другого boot.img."
    cmp -s -- kernel "$stage/original/kernel" || die "Ядро не совпадает с исходным ядром Evolution X."
    # This target runs 64-bit Android. The init in the ramdisk must come from the pinned APK.
    unzip -p "$apk" 'lib/arm64-v8a/libmagiskinit.so' > expected-init || die "Не удалось извлечь magiskinit."
    cmp -s -- expected-init patched-init || die "Ramdisk содержит другой magiskinit."
)

evo_magisk_flash() {
    local stage=$1 wanted_slot=$2 wanted_serial=$3 product fbslot partition size bytes deadline
    verify_evo || die "Не удалось подтвердить Evolution X перед перезагрузкой."
    [[ $serial == "$wanted_serial" && $slot == "$wanted_slot" ]] || die "Устройство или слот изменились."
    say "Сохрани исходный образ для отката: $stage/original-boot.img"
    check_in_bootloader
    product=$bootloader_product
    fbslot=$slot
    local slotted
    slotted=$(fastboot_var has-slot:boot) || slotted=''
    [[ -z $slotted || $slotted == yes ]] || die "Устройство сообщило, что у boot нет слотов. Запись отменена."
    partition="boot_$fbslot"
    # Some bootloaders omit partition-size; the exact verified OTA describes a 64 MiB boot.
    size=$(fastboot_var "partition-size:$partition") || size=67108864
    [[ $size =~ ^0[xX][[:xdigit:]]{1,12}$ || $size =~ ^[1-9][0-9]{0,13}$ ]] || die "Непонятный размер $partition."
    bytes=$(stat -c '%s' "$stage/patched-boot.img") || die "Не удалось определить размер результата."
    (( bytes > 0 && bytes <= size )) || die "Образ не помещается в $partition."
    say "Fastboot видит $product, серийный номер $serial, активный слот $fbslot."
    confirm "MAGISK-$product-$partition" "Подтверждаешь, что модули прежнего менеджера отключены, и хочешь записать проверенный патч в $partition на этом телефоне?" || die "Запись отменена."
    (cd "$stage" && sha256sum -c images.sha256) || die "Файлы образов изменились после проверки."
    [[ $(fastboot_var current-slot) == "$wanted_slot" ]] || die "Перед записью слот изменился."
    if ! fastboot -s "$serial" flash "$partition" "$stage/patched-boot.img"; then
        die "Fastboot сообщил ошибку. Для восстановления $partition сохрани $stage/original-boot.img."
    fi
    timeout 15 fastboot -s "$serial" reboot || die "Образ записан, загрузчик не смог перезапустить телефон."
    say "Жду загрузку Android. Разблокируй экран и разреши отладку USB, если появится запрос."
    deadline=$((SECONDS + 300))
    while [[ $(timeout 5 adb -s "$serial" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r\n') != 1 ]]; do
        (( SECONDS < deadline )) || die "За пять минут Android не подтвердил загрузку. Исходный $partition: $stage/original-boot.img."
        sleep 3
    done
    verify_evo || die "После перезагрузки не удалось подтвердить сборку Evolution X."
    [[ $serial == "$wanted_serial" && $slot == "$wanted_slot" ]] || die "После перезагрузки изменился слот или телефон. Исходный образ: $stage/original-boot.img."
    say "Android загрузился из $partition. Открой Magisk и проверь поле «Установлено». На запрос завершения настройки согласись в приложении."
}

install_magisk() (
    set -eo pipefail
    local program stage apk actual sha stock remote input_name candidate slot_before serial_before new_sha
    for program in unzip sha256sum sha1sum cmp timeout awk grep stat adb fastboot; do need "$program"; done
    verify_evo || die "Magisk можно ставить после загрузки целевой сборки Evolution X."
    [[ $slot == a || $slot == b ]] || die "Некорректный текущий слот Android."
    local running_version
    running_version=$(phone shell 'magisk -V 2>/dev/null' 2>/dev/null | tr -d '\r') || running_version=''
    if [[ $running_version =~ ^[0-9]+$ ]]; then
        say "Magisk уже доступен в запущенной системе (код версии: $running_version). Этап записи пропущен."
        return 0
    fi
    say 'Если ты уже включал модули в RKSU, отключи их в его менеджере и перезагрузи телефон перед установкой Magisk.'
    slot_before=$slot; serial_before=$serial
    say "Если в RKSU включены модули, прерви этап, отключи их в RKSU и перезагрузи телефон перед установкой Magisk."
    [[ -n "$serial_before" && -r "$boot_image" && -s "$boot_image" ]] || die "Нужны серийный номер и проверенный boot из этого архива."
    [[ $(uname -s) == Linux ]] || die "Для проверки пропатченного boot нужен Linux."
    stage=$(cd -- "$work" && mktemp -d -- "$(pwd -P)/magisk.XXXXXXXX") || die "Нет рабочего каталога."
    cp -- "$boot_image" "$stage/original-boot.img" || die "Не удалось сохранить boot для отката."
    apk="$stage/Magisk-v31.1.apk"
    sha=89cefac0a318afa39fb3880c45c87b036c05bc1ebf02a7a715b7f8d7c26ac6e7
    say "Скачиваю официальный Magisk v31.1. Рабочий каталог и стоковый boot для отката: $stage"
    firefox_files magisk "$apk" || die "Не удалось получить проверенный APK Magisk."
    actual=$(sha256sum < "$apk"); [[ ${actual%% *} == "$sha" ]] || die "SHA-256 APK не совпадает с релизом Magisk."
    phone install -r "$apk" || die "Android не установил Magisk v31.1. Данные прежнего приложения сохранены."
    stock=$(sha256sum < "$stage/original-boot.img"); stock=${stock%% *}
    [[ $stock == "$expected_boot_hash" ]] || die 'Исходный boot.img отличается от boot этой сборки. Запись отменена.'
    input_name="EvolutionX-rosemary-${stock:0:12}-${stage##*.}-boot.img"
    remote="/sdcard/Download/$input_name"
    phone shell 'mkdir -p /sdcard/Download' || die "Папка Download недоступна."
    phone push "$stage/original-boot.img" "$remote" || die "Не удалось передать исходный boot."
    actual=$(phone shell "toybox sha256sum '$remote'" | tr -d '\r') || die "Android не смог проверить исходный boot."
    [[ ${actual%% *} == "$stock" ]] || die "Boot на телефоне отличается от исходного."
    evo_magisk_inventory > "$stage/before.txt" || die "Не удалось прочитать каталог Download."
    phone shell am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -p com.topjohnwu.magisk >/dev/null || die "Не удалось открыть приложение Magisk."
    say "В Magisk нажми «Установка» → «Patch firmware / image» → «Select from storage». В «Загрузках» выбери $input_name, затем «Установить» (Let’s go)."
    say "Дождись надписи «All done!». Результат magisk_patched…img должен лежать в Download. Если в Magisk выбрана другая папка, скопируй результат в Download."
    read -r -p "Когда патч готов, нажми Enter в этом терминале: " _ || die "Ввод прерван."
    verify_evo || die "Подтверждение устройства потеряно."
    [[ $slot == "$slot_before" && $serial == "$serial_before" ]] || die "Устройство или слот изменились."
    evo_magisk_inventory > "$stage/after.txt" || die "Не удалось прочитать результат."
    candidate=$(evo_magisk_new_image "$stage/before.txt" "$stage/after.txt") || die "Нужен ровно один новый результат Magisk в Download. Повтори этап и создай один свежий патч."
    phone pull "$candidate" "$stage/patched-boot.img" || die "Не удалось забрать патч."
    new_sha=$(sha256sum < "$stage/patched-boot.img"); new_sha=${new_sha%% *}
    actual=$(phone shell "toybox sha256sum '$candidate'" | tr -d '\r') || die "Не удалось прочитать checksum результата в Android."
    [[ ${actual%% *} == "$new_sha" && "$new_sha" != "$stock" ]] || die "Полученный boot не прошёл проверку передачи или не пропатчен."
    evo_magisk_verify_patch "$stage" || die "Проверка пропатченного boot завершилась неудачно."
    (cd "$stage" && sha256sum original-boot.img patched-boot.img > images.sha256) || die "Не удалось сохранить хеши образов."
    say "Проверены исходный SHA-1 в ramdisk, ядро и magiskinit из официального APK. SHA-256 патча: $new_sha"
    evo_magisk_flash "$stage" "$slot_before" "$serial_before"
)
need flock
need sha256sum
need python3
if [[ $mode != prepare ]]; then
    [[ -t 0 ]] || die 'Для действий на телефоне открой обычный интерактивный терминал.'
    need adb
    need fastboot
    need timeout
fi
run_installer() {
    if [[ $mode == magisk ]]; then
        verify_evo
    elif [[ $mode != prepare ]]; then
        attach
        identify
        if [[ $mode == check ]]; then
            check_in_bootloader
            timeout 15 fastboot -s "$serial" reboot || die 'Для выхода из fastboot выбери Start или Reboot на Redmi.'
            say 'Проверка закончена. Телефон перезагружается в Android.'
            return 0
        fi
    fi
    if [[ $mode == magisk && -z $rom && -f $boot_image ]] &&
       [[ $(sha256sum < "$boot_image" | cut -d' ' -f1) == "$expected_boot_hash" ]]; then
        say "Проверен ранее сохранённый исходный boot Evolution X: $boot_image"
    else
        prepare_rom
    fi
    if [[ $mode == prepare ]]; then
        say 'Проверка завершена. Такой запуск не обращается к телефону.'
        exit 0
    fi
    if [[ $mode == install ]]; then
        install_rom
        say 'В Evolution X 11.7 уже встроен RKSU. С ним и Magisk одновременно держи модули только в Magisk.'
        say 'Чтобы добавить Magisk сейчас, дождись полной загрузки Evolution X, разблокируй экран, включи отладку по USB и подтверди ключ этого ноутбука.'
        printf 'Введи MAGISK для установки или нажми Enter, чтобы закончить: '
        read -r choice || choice=''
        if [[ $choice != MAGISK ]]; then
            say 'Для отдельного запуска шага Magisk используй этот же .sh с аргументом --magisk.'
            exit 0
        fi
    fi
    install_magisk
}

mkdir -p -- "$work"
lock="$work/installer.lock"
exec 9>>"$lock"
if flock -n -E 75 9; then
    # Bash saves fd 9 with close-on-exec while this function runs. ADB cannot inherit it.
    run_installer 9>&-
else
    status=$?
    exec 9>&-
    (( status == 75 )) || die "Ошибка flock (код $status). Файл: $lock"
    say 'Установщик занят. Если первое окно открыто, продолжай в нём.'
    if command -v fuser >/dev/null; then fuser -v -- "$lock" >&2 || true; fi
    die 'Если первого окна нет, пришли вывод с именами процессов. Оставь кабель подключённым.'
fi
