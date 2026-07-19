// Частина 3. Шість запитів зростаючої складності.
// Розгорнуті пояснення до кожного — в README, розділ "Частина 3".

// Запит 1. Фільми жанру Thriller із середнім рейтингом вище 4.0.
MATCH (m:Movie)-[:HAS_GENRE]->(:Genre {name: 'Thriller'})
MATCH (:User)-[r:RATED]->(m)
WITH m, avg(r.rating) AS avgRating, count(r) AS ratingsCount
WHERE avgRating > 4.0
RETURN m.title AS title, round(avgRating, 2) AS avgRating, ratingsCount
ORDER BY avgRating DESC;

// Запит 2. Користувачі, що поставили оцінку 5 більш ніж 50 фільмам.
MATCH (u:User)-[r:RATED]->(:Movie)
WHERE r.rating = 5
WITH u, count(r) AS fiveStarCount
WHERE fiveStarCount > 50
RETURN u.userId AS userId, fiveStarCount
ORDER BY fiveStarCount DESC;

// Запит 3. Фільми, які користувачі 1 та 2 обидва оцінили на 4+.
MATCH (u1:User {userId: 1})-[r1:RATED]->(m:Movie)<-[r2:RATED]-(u2:User {userId: 2})
WHERE r1.rating >= 4 AND r2.rating >= 4
RETURN m.title AS title, r1.rating AS ratingUser1, r2.rating AS ratingUser2;

// Запит 4. Жанри за середнім рейтингом та кількістю оцінок.
MATCH (g:Genre)<-[:HAS_GENRE]-(:Movie)<-[r:RATED]-(:User)
WITH g, avg(r.rating) AS avgRating, count(r) AS ratingsCount
RETURN g.name AS genre, round(avgRating, 2) AS avgRating, ratingsCount
ORDER BY avgRating DESC;

// Запит 5. Рекомендації для користувача 1: фільми, які він не бачив,
// але високо оцінили користувачі зі схожими смаками. Голос кожного
// користувача зважується його схожістю (кількістю спільних фільмів,
// оцінених обома на 4+).
MATCH (me:User {userId: 1})-[r1:RATED]->(m:Movie)<-[r2:RATED]-(peer:User)
WHERE r1.rating >= 4 AND r2.rating >= 4
WITH me, peer, count(m) AS similarity
MATCH (peer)-[r3:RATED]->(rec:Movie)
WHERE r3.rating >= 4
  AND NOT EXISTS { (me)-[:RATED]->(rec) }
RETURN rec.title AS recommendation,
       sum(similarity) AS score,
       count(DISTINCT peer) AS peersVoted
ORDER BY score DESC;

// Запит 6. Найкоротший ланцюжок між користувачами 1 і 6040
// через спільно оцінені фільми.
MATCH p = shortestPath(
  (u1:User {userId: 1})-[:RATED*]-(u2:User {userId: 6040})
)
RETURN [n IN nodes(p) |
         CASE WHEN n:User THEN 'User ' + toString(n.userId)
              ELSE n.title END] AS chain,
       length(p) AS pathLength;
