// Частина 2. Створення обмежень та завантаження вузлів.
// Виконується через cypher-shell або Neo4j Browser. CSV-файли лежать
// у ./import, який змонтовано в контейнер як /var/lib/neo4j/import.

// --- Обмеження унікальності -------------------------------------------
// Створюються до завантаження: по-перше, гарантія відсутності дублів
// на рівні бази, по-друге, constraint автоматично будує індекс,
// без якого кожен MERGE шукав би вузол повним перебором.

CREATE CONSTRAINT user_id_unique IF NOT EXISTS
FOR (u:User) REQUIRE u.userId IS UNIQUE;

CREATE CONSTRAINT movie_id_unique IF NOT EXISTS
FOR (m:Movie) REQUIRE m.movieId IS UNIQUE;

CREATE CONSTRAINT genre_name_unique IF NOT EXISTS
FOR (g:Genre) REQUIRE g.name IS UNIQUE;

// --- 1. Користувачі ----------------------------------------------------
// MERGE по ключу userId: повторний запуск скрипту не створить дублів.
// Всі числові поля явно приводяться через toInteger, бо LOAD CSV
// читає кожну клітинку як рядок.

LOAD CSV WITH HEADERS FROM 'file:///users.csv' AS row
MERGE (u:User {userId: toInteger(row.userId)})
SET u.gender     = row.gender,
    u.age        = toInteger(row.age),
    u.occupation = toInteger(row.occupation);

// --- 2. Фільми ---------------------------------------------------------
// Окремої колонки року в датасеті немає — рік зашитий у кінці назви
// у форматі "Назва (1995)", тому витягуємо його зрізом останніх
// символів. title лишається без змін, як в оригінальних даних.

LOAD CSV WITH HEADERS FROM 'file:///movies.csv' AS row
MERGE (m:Movie {movieId: toInteger(row.movieId)})
SET m.title = row.title,
    m.year  = toInteger(substring(row.title, size(row.title) - 5, 4));

// --- 3. Жанри та зв'язок HAS_GENRE --------------------------------------
// Жанри в movies.csv записані рядком через "|", тому розбиваємо його
// і розгортаємо через UNWIND. Ребер HAS_GENRE лише ~6.4 тис., тому
// батчування тут не потрібне — на відміну від оцінок.

LOAD CSV WITH HEADERS FROM 'file:///movies.csv' AS row
MATCH (m:Movie {movieId: toInteger(row.movieId)})
UNWIND split(row.genres, '|') AS genreName
MERGE (g:Genre {name: genreName})
MERGE (m)-[:HAS_GENRE]->(g);

// --- Індекси (до завантаження ребер) ------------------------------------
// Окремі CREATE INDEX тут не потрібні: кожен constraint унікальності
// вже створив RANGE-індекс по своєму полю. Завантаження ребер шукає
// вузли рівно по двох полях — User.userId та Movie.movieId — і обидва
// вже покриті. Спроба створити індекс поверх constraint-індексу
// завершилась би помилкою "already exists".
// Перевіряємо стан:

SHOW INDEXES YIELD name, labelsOrTypes, properties, type, state
RETURN name, labelsOrTypes, properties, type, state;

// --- 4. Ребра RATED (оцінки) ---------------------------------------------
// Мільйон оцінок в одній транзакції не проходить — вона впаде по пам'яті
// або таймауту, тому apoc.periodic.iterate ріже роботу на батчі
// по 10 тис. рядків, кожен у своїй транзакції.
// Вузли шукаються через MATCH (вони вже створені вище), ребро — MERGE,
// щоб повторний запуск не плодив дублів. Через цей MERGE лишаємо
// parallel: false: паралельні потоки, які одночасно пишуть ребра
// одного й того самого користувача, ризикують дедлоком.

CALL apoc.periodic.iterate(
  "LOAD CSV WITH HEADERS FROM 'file:///ratings.csv' AS row RETURN row",
  "MATCH (u:User  {userId:  toInteger(row.userId)})
   MATCH (m:Movie {movieId: toInteger(row.movieId)})
   MERGE (u)-[r:RATED]->(m)
   SET r.rating    = toInteger(row.rating),
       r.timestamp = toInteger(row.timestamp)",
  {batchSize: 10000, parallel: false}
)
YIELD batches, total, failedBatches, errorMessages
RETURN batches, total, failedBatches, errorMessages;

// --- Перевірка результату (з завдання) -----------------------------------
// Очікувано: 6040 користувачів, 3883 фільми, 1 000 209 оцінок.

MATCH (u:User) RETURN count(u) AS users;
MATCH (m:Movie) RETURN count(m) AS movies;
MATCH ()-[r:RATED]->() RETURN count(r) AS ratings;
