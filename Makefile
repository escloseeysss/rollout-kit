HELM ?= helm
export HELM
export KUBECONFIG := /dev/null

.PHONY: lint test demo
lint:
	$(HELM) lint --strict chart
	$(HELM) lint --strict chart -f examples/dev.yaml
	$(HELM) lint --strict chart -f examples/production.yaml

test: lint
	ruby tests/render_test.rb

demo:
	$(HELM) template orders chart -f examples/production.yaml
