# Extract Aurora packages locally, using hashes from the Aurora package database.
.PHONY: tools
tools:
	mkdir -p .tools
	cd .tools && set -eu; \
	for pkg in mil-hwx-compiler omarchy-ane-tools; do \
		url=$$(pacman -Sddp --print-format '%l' "$$pkg"); \
		hash=$$(pacman -Sddp --print-format '%h' "$$pkg"); \
		curl -fsSL "$$url" -o "$$pkg.pkg"; \
		echo "$$hash  $$pkg.pkg" | sha256sum -c -; \
		bsdtar -xf "$$pkg.pkg" usr; \
		rm "$$pkg.pkg"; \
	done
