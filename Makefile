.PHONY: build test test-protocols app dmg install bump-patch bump-minor cert clean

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

dmg:
	bash scripts/build-app.sh --dmg

install:
	bash scripts/build-app.sh --install

bump-patch:
	bash scripts/bump-version.sh patch

bump-minor:
	bash scripts/bump-version.sh minor

cert:
	bash scripts/setup-dev-cert.sh

clean:
	rm -rf .build dist
