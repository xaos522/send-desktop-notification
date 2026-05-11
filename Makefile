PKGNAME ?= send-desktop-notification
PREFIX ?= /usr

SYSTEMD ?= true

SHARE_DIR = $(DESTDIR)$(PREFIX)/share
LIB_DIR = $(DESTDIR)$(PREFIX)/lib
BIN_DIR = $(DESTDIR)$(PREFIX)/local/bin
MAN_DIR = $(SHARE_DIR)/man

.PHONY: install uninstall

install:
	@if test "$(shell id -u)" != 0; then \
		echo "You are not root, run this target as root please."; \
		exit 1; \
	fi
	@echo "					     	   Installing "
	@echo
	@install -Dm744 -t "$(BIN_DIR)/" send-desktop-notification.sh;
	@# Systemd init system
	@if test "$(SYSTEMD)" = true; then \
		echo "Installing systemd .service file"; \
		install -Dm644 -t "$(LIB_DIR)/systemd/system/" send-desktop-notification.service; \
	 fi

uninstall:
	@echo "Uninstalling send-desktop-notification"
	@if test "$(shell id -u)" != 0; then \
		echo "You are not root, run this target as root please."; \
		exit 1; \
	fi
	@rm -f "$(LIB_DIR)/systemd/system/send-desktop-notification.service"
	@rm -f "$(BIN_DIR)/send-desktop-notification.sh"
