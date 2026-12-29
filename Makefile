.PHONY: test scorecard check-10

test:
	bash tests/run_all.sh

scorecard:
	python3 tests/scorecard.py ./bin/cluster-browser

check-10:
	bash scripts/check-10.sh
