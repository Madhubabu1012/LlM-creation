.PHONY: test compile mock-up down

compile:
	python3 -m compileall -q app tests scripts

test:
	pytest -q

mock-up:
	docker compose -f docker-compose.yml -f docker-compose.mock.yml up --build -d

down:
	docker compose down
