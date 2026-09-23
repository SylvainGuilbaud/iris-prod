docker compose --env-file .env.test -p iris-prod down
docker run --rm -v iris-prod_iris-data:/iris-data ubuntu \
  bash -c "chown -R 51773:51773 /iris-data && chmod -R u+rwX /iris-data"

docker compose --env-file .env.test -p iris-prod up -d
