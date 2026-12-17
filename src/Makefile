# Default target - build the project
.DEFAULT_GOAL := default

# Check Go version (minimum: 1.25.0)
check-go-version:
	@GO_VERSION=$$(go version | awk '{print $$3}' | sed 's/go//'); \
	REQUIRED_VERSION="1.25.0"; \
	if [ -z "$$GO_VERSION" ]; then \
		echo "Error: Go is not installed or not in PATH"; \
		exit 1; \
	fi; \
	COMPARE=$$(printf '%s\n%s\n' "$$REQUIRED_VERSION" "$$GO_VERSION" | sort -V | head -n1); \
	if [ "$$COMPARE" != "$$REQUIRED_VERSION" ]; then \
		echo "Error: Go version $$GO_VERSION is below required version $$REQUIRED_VERSION"; \
		echo "Please upgrade Go to version $$REQUIRED_VERSION or higher"; \
		exit 1; \
	fi; \
	echo "✓ Go version $$GO_VERSION meets requirement ($$REQUIRED_VERSION)"

# Build version: 12-char commit SHA, with "-dirty" when tracked files other than
# the build outputs (bin/mcc, conf/docker/tool/mcc) have uncommitted changes.
# Evaluated once so that both binaries carry the same value.
# Falls back to the Go VCS stamp, then "dev", when git is unavailable.
GIT_SHA := $(shell git rev-parse --short=12 HEAD 2>/dev/null)
GIT_DIRTY := $(shell git status --porcelain --untracked-files=no -- .. ':!../bin/mcc' ':!../conf/docker/tool/mcc' 2>/dev/null)
VERSION := $(GIT_SHA)$(if $(and $(GIT_SHA),$(GIT_DIRTY)),-dirty,)
LDFLAGS := $(if $(VERSION),-ldflags "-X github.com/mc-admin-cli/mcc/src/cmd.version=$(VERSION)",)

default: check-go-version health-check-tool
	@echo "Building mcc..."
	@go build $(LDFLAGS) -o ../bin/mcc
	@echo "✓ Build completed: ../bin/mcc"
linux-arm: check-go-version
	@GOOS=linux GOARCH=arm go build $(LDFLAGS) -o ../bin/mcc
#windows 64bint
win: check-go-version
	@GOOS=windows GOARCH=amd64 go build $(LDFLAGS) -o ../bin/mcc.exe
#windows 32bit
win86: check-go-version
	@GOOS=windows GOARCH=386 go build $(LDFLAGS) -o ../bin/mcc.exe
mac: check-go-version
	@GOOS=darwin GOARCH=amd64 go build $(LDFLAGS) -o ../bin/mcc
mac-arm: check-go-version
	@GOOS=darwin GOARCH=arm64 go build $(LDFLAGS) -o ../bin/mcc
clean:
	@rm -v ../bin/mcc ../bin/mcc.exe
health-check-tool:
	@echo "Building health-check-tool..."
	@CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build $(LDFLAGS) -o ../conf/docker/tool/mcc
	@echo "✓ Health-check-tool built: ../conf/docker/tool/mcc"
