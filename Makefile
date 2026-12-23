# Set Den up, run it and test it. "make" on its own sets up everything; "make help" lists the rest.
# Setting up is setup.sh's work: this only gives it, and the commands for working on Den, short names.

.DEFAULT_GOAL := setup

# The folders have some of these names too, so make must not take them for files.
.PHONY: setup computer iphone ipad android tv server web web-dev docs docs-dev xcode \
	test test-server test-web test-mac test-ios test-android help

##@ Set up

setup: ## Everything: this computer, then each phone, tablet and TV you say yes to
	@./setup.sh everything

computer: ## Share the videos on this Mac or Linux computer
	@./setup.sh computer

iphone: ## Put Den on the iPhone or iPad connected to this Mac
	@./setup.sh iphone

ipad: iphone

android: ## Put Den on the Android phone connected to this computer
	@./setup.sh android

tv: ## Put Den on an Android TV: make tv TV=192.168.1.20, or it asks
	@./setup.sh tv $(TV)

##@ Work on it

server: ## Run the folder server in this window
	python3 server/den_server.py

web: web/node_modules ## Build Den in a browser, which the server then serves
	cd web && npm run build

web-dev: web/node_modules ## Run Den in a browser with live changes, against the server on this computer
	cd web && npm run dev

docs: docs/web/node_modules ## Build the website and check its links
	cd docs/web && npm run check && npm run build && npm run links

docs-dev: docs/web/node_modules ## Run the website with live changes
	cd docs/web && npm run dev

xcode: ## Make the Xcode project and open it
	cd ios && xcodegen generate && open Den.xcodeproj

web/node_modules: web/package-lock.json
	cd web && npm ci --no-audit --no-fund
	@touch $@

docs/web/node_modules: docs/web/package-lock.json
	cd docs/web && npm ci --no-audit --no-fund
	@touch $@

##@ Test

# The Mac and iPhone tests need Swift, so elsewhere "make test" leaves them out.
test: test-server test-web $(if $(filter Darwin,$(shell uname)),test-mac test-ios) test-android ## Every test this computer can run

test-server: ## The folder server
	cd server && python3 -m unittest

test-web: web/node_modules ## Den in a browser and its admin pages
	cd web && npm test && npm run check

test-mac: ## Den for the Mac
	cd mac && swift test

test-ios: ## The iPhone and iPad app's rules and services
	cd ios/DenKit && swift test

test-android: ## The Android apps, with lint
	@if [ -z "$$JAVA_HOME" ] && [ -d /opt/homebrew/opt/openjdk@17 ]; then \
		export JAVA_HOME=/opt/homebrew/opt/openjdk@17; fi; \
	cd android && ./gradlew testDebugUnitTest lintDebug

help: ## Show this list
	@awk 'BEGIN { FS = ":.*## " } \
		/^##@ / { printf "\n%s\n", substr($$0, 5) } \
		/^[a-z][a-z -]*:.*## / { printf "  make %-14s %s\n", $$1, $$2 }' Makefile
	@echo
