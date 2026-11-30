# Runs install-rstudio-daily.sh in Ubuntu containers and confirms an RStudio
# installation.

CODENAMES := jammy noble resolute

TARGETS := $(CODENAMES:%=%-amd64) $(CODENAMES:%=%-arm64)

.PHONY: test $(TARGETS)

test: $(TARGETS)

$(TARGETS): CODENAME = $(firstword $(subst -, ,$@))
$(TARGETS): ARCH = $(lastword $(subst -, ,$@))
$(TARGETS):
	docker run --rm \
		--platform linux/$(ARCH) \
		-e DEBIAN_FRONTEND=noninteractive \
		-v "$(CURDIR)/install-rstudio-daily.sh:/install-rstudio-daily.sh:ro" \
		ubuntu:$(CODENAME) \
		bash -euc ' \
			apt-get update -qq; \
			apt-get install -y -qq curl jq ca-certificates; \
			/install-rstudio-daily.sh; \
			dpkg-query -W rstudio; \
			test -x /usr/lib/rstudio/rstudio'
