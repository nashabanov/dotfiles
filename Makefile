.PHONY: lint test check bootstrap bootstrap-fresh links doctor update brew-cleanup uninstall

check: doctor
	$(MAKE) lint test

lint:
	shellcheck mise/lib/*.sh mise/tasks/agent/* mise/tasks/dotfiles/* scripts/*.sh lib/*.sh tests/*.sh
	ruff check lib/ mise/lib/
	stylua --check nvim
	selene nvim
	@for file in zsh/.zshrc zsh/*.zsh; do zsh -n "$$file" || exit; done

test:
	@for file in tests/*.sh; do echo "RUN: $$file"; bash "$$file" || exit; done
	@for file in nvim/tests/*.lua; do echo "RUN: $$file"; nvim --headless -u NONE -i NONE -l "$$file" || exit; done

bootstrap-fresh: bootstrap

bootstrap:
	bash scripts/bootstrap.sh $(BOOTSTRAP_FLAGS)

links:
	bash scripts/symlinks.sh $(LINKS_FLAGS)

doctor:
	bash scripts/doctor.sh

update:
	bash mise/tasks/dotfiles/update

brew-cleanup:
	brew bundle cleanup --file="$(CURDIR)/Brewfile"

uninstall:
	bash scripts/uninstall.sh $(UNINSTALL_FLAGS)
