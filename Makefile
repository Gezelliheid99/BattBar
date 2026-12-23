.PHONY: build test test-protocols app install cert clean

build:
	swift build -c release --product BattBar
	swift build -c release --product battbar-probe

test:
	swift run BattBarCoreTests

test-protocols:
	@for f in Protocols/*.json; do \
		echo "==> Testing $$f"; \
		swift run battbar-probe test "$$f" || exit 1; \
	done

app:
	bash scripts/build-app.sh

install:
	bash scripts/build-app.sh --install

cert:
	bash scripts/setup-dev-cert.sh

clean:
	rm -rf .build dist
