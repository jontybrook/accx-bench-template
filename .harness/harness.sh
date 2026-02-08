#!/bin/bash
set -e

cd "$(dirname "$0")"

DEFAULT_PASSWORD="changeme"
OG_ARCHIVE="harness.enc.zip"    # committed, immutable, default password
LOCAL_ARCHIVE="harness.local.zip" # gitignored, user's password

# ─── State detection ────────────────────────────────────────────────────────────

INITIALIZED=false
HAS_FILES=false
HAS_LOCAL=false
HAS_OG=false

[ -f ".initialized" ] && INITIALIZED=true
[ -d "files" ] && [ "$(ls -A files 2>/dev/null)" ] && HAS_FILES=true
[ -f "$LOCAL_ARCHIVE" ] && HAS_LOCAL=true
[ -f "$OG_ARCHIVE" ] && HAS_OG=true

# ─── UI helpers ─────────────────────────────────────────────────────────────────

BOLD="\033[1m"
DIM="\033[2m"
GREEN="\033[32m"
YELLOW="\033[33m"
RED="\033[31m"
CYAN="\033[36m"
RESET="\033[0m"

banner() {
  echo ""
  echo -e "${BOLD}┌─────────────────────────────────────┐${RESET}"
  echo -e "${BOLD}│  AccX — Internal Tools              │${RESET}"
  echo -e "${BOLD}└─────────────────────────────────────┘${RESET}"
  echo ""
}

# ─── First-time setup ──────────────────────────────────────────────────────────

first_time_setup() {
  banner

  echo -e "  ${CYAN}First-time setup${RESET}"
  echo -e "  ${DIM}Decrypting files with default password...${RESET}"
  echo ""

  if ! unzip -q -o -P "$DEFAULT_PASSWORD" "$OG_ARCHIVE" 2>/dev/null; then
    echo -e "  ${RED}Failed to decrypt with default password.${RESET}"
    echo -e "  ${DIM}The archive may be corrupted. Try re-cloning the repo.${RESET}"
    exit 1
  fi

  echo -e "  ${GREEN}✓ Decrypted.${RESET} Now choose a password to protect these files."
  echo ""

  while true; do
    echo -n -e "  ${BOLD}New password:     ${RESET}"
    read -s NEW_PASS
    echo ""

    if [ -z "$NEW_PASS" ]; then
      echo -e "  ${RED}Password cannot be empty.${RESET}"
      echo ""
      continue
    fi

    echo -n -e "  ${BOLD}Confirm password: ${RESET}"
    read -s CONFIRM_PASS
    echo ""

    if [ "$NEW_PASS" != "$CONFIRM_PASS" ]; then
      echo -e "  ${RED}Passwords don't match. Try again.${RESET}"
      echo ""
      continue
    fi

    break
  done

  zip -q -P "$NEW_PASS" -r "$LOCAL_ARCHIVE" files/
  rm -rf files
  touch .initialized

  echo ""
  echo -e "  ${GREEN}✓ Setup complete.${RESET}"
  echo -e "  ${DIM}Run this script again to access files.${RESET}"
  echo ""
}

# ─── Files already decrypted ────────────────────────────────────────────────────

files_exposed() {
  banner

  echo -e "  ${YELLOW}⚠  Files are currently decrypted.${RESET}"
  echo -e "  ${DIM}Anyone with repo access can read them.${RESET}"
  echo ""
  echo -n -e "  Encrypt and clean up? [${BOLD}Y${RESET}/n]: "
  read CHOICE
  CHOICE=${CHOICE:-Y}

  case "$CHOICE" in
    [Yy]*)
      echo ""
      echo -n -e "  ${BOLD}Password: ${RESET}"
      read -s PASSWORD
      echo ""

      if [ -z "$PASSWORD" ]; then
        echo -e "  ${RED}Password cannot be empty.${RESET}"
        exit 1
      fi

      rm -f "$LOCAL_ARCHIVE"
      zip -q -P "$PASSWORD" -r "$LOCAL_ARCHIVE" files/
      rm -rf files

      echo ""
      echo -e "  ${GREEN}✓ Encrypted and cleaned up.${RESET}"
      echo ""
      ;;
    *)
      echo -e "  ${DIM}Cancelled. Files remain decrypted.${RESET}"
      echo ""
      ;;
  esac
}

# ─── Normal decrypt flow ────────────────────────────────────────────────────────

normal_flow() {
  banner

  echo -n -e "  ${BOLD}Password: ${RESET}"
  read -s PASSWORD
  echo ""

  if [ -z "$PASSWORD" ]; then
    echo -e "  ${RED}Password cannot be empty.${RESET}"
    exit 1
  fi

  echo ""

  if ! unzip -q -o -P "$PASSWORD" "$LOCAL_ARCHIVE" 2>/dev/null; then
    echo -e "  ${RED}Decryption failed — wrong password?${RESET}"
    exit 1
  fi

  echo -e "  ${GREEN}✓ Files decrypted.${RESET} Browse them at ${BOLD}.harness/files/${RESET}"
  echo ""
  echo -e "  ${DIM}Files are gitignored but readable by anyone with repo access.${RESET}"
  echo -e "  ${DIM}When you're done, come back here and press a key to re-encrypt.${RESET}"
  echo ""
  echo -e "  ${CYAN}[Enter]${RESET}  Re-encrypt and clean up"
  echo -e "  ${CYAN}[q]${RESET}      Keep files decrypted and exit"
  echo ""
  echo -n -e "  ${DIM}Waiting...${RESET} "

  read -n 1 -s KEY
  echo ""
  echo ""

  if [ "$KEY" = "q" ] || [ "$KEY" = "Q" ]; then
    echo -e "  ${YELLOW}Files left decrypted.${RESET}"
    echo -e "  ${DIM}Run this script again when you want to re-encrypt.${RESET}"
    echo ""
  else
    rm -f "$LOCAL_ARCHIVE"
    zip -q -P "$PASSWORD" -r "$LOCAL_ARCHIVE" files/
    rm -rf files

    echo -e "  ${GREEN}✓ Re-encrypted and cleaned up.${RESET}"
    echo ""
  fi
}

# ─── Main ───────────────────────────────────────────────────────────────────────

if $HAS_FILES; then
  files_exposed
elif ! $INITIALIZED && $HAS_OG; then
  first_time_setup
elif $HAS_LOCAL; then
  normal_flow
else
  banner
  echo -e "  ${RED}No archive found.${RESET}"
  if $INITIALIZED; then
    echo -e "  ${DIM}Local archive (${LOCAL_ARCHIVE}) is missing. Delete .initialized and re-run${RESET}"
    echo -e "  ${DIM}to set up again from the original archive.${RESET}"
  fi
  echo ""
  exit 1
fi
