// Частина 5. Графові алгоритми через GDS.

// ===== 5.1. PageRank на графі фільмів =====

// 5.1 Крок 1. Матеріалізуємо ребра фільм-фільм через спільних користувачів.
MATCH (m1:Movie)<-[r1:RATED]-(u:User)-[r2:RATED]->(m2:Movie)
WHERE r1.rating >= 4 AND r2.rating >= 4 AND id(m1) < id(m2)
WITH m1, m2, count(u) AS weight
WHERE size([(m1)<-[:RATED]-() | 1]) > 20
  AND size([(m2)<-[:RATED]-() | 1]) > 20
WITH m1, m2, weight
ORDER BY weight DESC
LIMIT 50000
MERGE (m1)-[co:CO_RATED]-(m2)
SET co.weight = weight;

// 5.1 Візуалізація для звіту: 30 найсильніших пар CO_RATED
// (скриншот part5_corated.png; виконувати між матеріалізацією
// та видаленням ребер).
MATCH (m1:Movie)-[c:CO_RATED]-(m2:Movie)
RETURN m1, c, m2
ORDER BY c.weight DESC LIMIT 30;

// 5.1 Крок 2. Створюємо проєкцію на основі матеріалізованих ребер.
CALL gds.graph.project(
  'movieGraph',
  'Movie',
  { CO_RATED: { orientation: 'UNDIRECTED', properties: 'weight' } }
)
YIELD graphName, nodeCount, relationshipCount;

// 5.1 Крок 3. PageRank з урахуванням ваги ребер, топ-10 фільмів.
CALL gds.pageRank.stream('movieGraph', {
  relationshipWeightProperty: 'weight'
})
YIELD nodeId, score
RETURN gds.util.asNode(nodeId).title AS movie,
       round(score, 4) AS pageRank
ORDER BY pageRank DESC
LIMIT 10;

// 5.1 Крок 4. Видаляємо проєкцію та тимчасові ребра.
CALL gds.graph.drop('movieGraph');
MATCH ()-[co:CO_RATED]-() DELETE co;

// ===== 5.2. Виявлення спільнот (Louvain) =====

// 5.2 Крок 1. Матеріалізуємо ребра користувач-користувач через спільні
// фільми. Поріг rating = 5 замість >= 4: з порогом >= 4 запит падає
// по ліміту пам'яті транзакції (пари користувачів навколо
// фільмів-супервузлів вибухають комбінаторно), завдання для цього
// випадку передбачає підвищення порога.
MATCH (u1:User)-[r1:RATED]->(m:Movie)<-[r2:RATED]-(u2:User)
WHERE r1.rating = 5 AND r2.rating = 5 AND id(u1) < id(u2)
WITH u1, u2, count(m) AS weight
WITH u1, u2, weight
ORDER BY weight DESC
LIMIT 50000
MERGE (u1)-[sim:SIMILAR]-(u2)
SET sim.weight = weight;

// 5.2 Візуалізація для звіту: 30 найсильніших пар SIMILAR
// (скриншот part5_similar.png).
MATCH (u1:User)-[s:SIMILAR]-(u2:User)
WHERE u1.userId < u2.userId
RETURN u1, s, u2
ORDER BY s.weight DESC LIMIT 30;

// 5.2 Крок 2. Створюємо проєкцію.
CALL gds.graph.project(
  'userSimilarity',
  'User',
  { SIMILAR: { orientation: 'UNDIRECTED', properties: 'weight' } }
)
YIELD graphName, nodeCount, relationshipCount;

// 5.2 Крок 3. Louvain: шукаємо спільноти, номер спільноти пишемо
// у властивість community вузла User — вона потрібна далі
// для аналізу жанрів по кластерах.
CALL gds.louvain.write('userSimilarity', {
  writeProperty: 'community',
  relationshipWeightProperty: 'weight'
})
YIELD communityCount, modularity, nodePropertiesWritten
RETURN communityCount, round(modularity, 4) AS modularity, nodePropertiesWritten;

// 5.2 Крок 4. Розміри спільнот, 10 найбільших.
MATCH (u:User)
WITH u.community AS community, count(*) AS size
RETURN community, size
ORDER BY size DESC
LIMIT 10;

// 5.2 Крок 4б. Три найпопулярніші жанри кожної з 10 найбільших спільнот
// (за фільмами, які учасники спільноти оцінили високо).
MATCH (u:User)
WITH u.community AS community, count(*) AS size
ORDER BY size DESC
LIMIT 10
CALL {
  WITH community
  MATCH (u2:User {community: community})-[r:RATED]->(:Movie)-[:HAS_GENRE]->(g:Genre)
  WHERE r.rating >= 4
  WITH g.name AS genre, count(*) AS cnt
  ORDER BY cnt DESC
  LIMIT 3
  RETURN collect(genre) AS topGenres
}
RETURN community, size, topGenres;

// 5.2 Крок 5. Видаляємо проєкцію та тимчасові ребра.
CALL gds.graph.drop('userSimilarity');
MATCH ()-[sim:SIMILAR]-() DELETE sim;

// ===== 5.3. Найкоротший шлях між користувачами (Dijkstra) =====

// 5.3 Крок 1. Проєкція та сама, що для Louvain — пересотворюємо,
// бо в 5.2 вона видалена (поріг rating = 5 з тієї ж причини).
MATCH (u1:User)-[r1:RATED]->(m:Movie)<-[r2:RATED]-(u2:User)
WHERE r1.rating = 5 AND r2.rating = 5 AND id(u1) < id(u2)
WITH u1, u2, count(m) AS weight
WITH u1, u2, weight
ORDER BY weight DESC
LIMIT 50000
MERGE (u1)-[sim:SIMILAR]-(u2)
SET sim.weight = weight;

CALL gds.graph.project(
  'userGraph',
  'User',
  { SIMILAR: { orientation: 'UNDIRECTED', properties: 'weight' } }
)
YIELD graphName, nodeCount, relationshipCount;

// 5.3 Крок 2. Дейкстра для шести пар користувачів: пари всередині
// одного кластера Louvain і між різними кластерами. Ваги ребер
// не передаються навмисно: вага SIMILAR — це схожість (більше =
// ближче), а Дейкстра трактує вагу як вартість (більше = далі),
// тому шлях рахується у кроках.
UNWIND [[17, 33], [17, 27], [10, 58], [27, 151], [33, 62], [10, 17]] AS pair
MATCH (s:User {userId: pair[0]}), (t:User {userId: pair[1]})
CALL gds.shortestPath.dijkstra.stream('userGraph', {
  sourceNode: s,
  targetNode: t
})
YIELD totalCost, nodeIds
RETURN pair[0] AS fromUser, pair[1] AS toUser,
       totalCost AS pathLength,
       [n IN gds.util.asNodes(nodeIds) | n.userId] AS path;

// 5.3 Крок 3. Видаляємо проєкцію.
CALL gds.graph.drop('userGraph');
