# Каталог схем

24 готовые схемы на лучах для Мур-Глитча: двери и замки, свет и сигналы, музыка, память и нейроны.
У каждой есть **код**. Скопируй его, вставь в игре — и получишь чертёж: призрак покажет, что куда ставить,
а блоки сами повернутся и настроятся. Нейроны приходят уже выученными.

## Как вставить схему

1. Скопируй код схемы целиком — он начинается с `murschema1:`. На GitHub у блока с кодом есть кнопка копирования.
2. В игре открой **Тетрадь схем**: клавиша **N** или кнопка в журнале.
3. Внизу списка нажми **+ Вставить схему по коду**. Схема появится в разделе «Мои схемы».
4. Нажми **Построить по схеме** и нажимай на призраки: нужный блок встанет из рюкзака сам.

Рецепты блоков открываются, когда в руках побывала горелка, зеркало или копилка, а потом датчик; первый чип «Нейрон» дарит
Звездочёт за кодовый замок. Огоньку под крышей и ночью нужен уголь.

## Как поделиться своей

1. Построй схему и встань рядом с ней.
2. В тетради нажми **+ Запомнить мою схему** — запомнятся блоки вокруг котика: по 12 клеток в стороны и 10 вверх.
3. На её странице нажми **Код** — код ляжет в буфер обмена. Отправь его другу в любом мессенджере.
4. На сервере есть и второй путь: кнопка **В мир** кладёт схему в тетрадь этого мира — её видят все, кто там играет.

Код — обычный текст: в нём блоки, их места, повороты и настройки, а у нейронов — веса и порог. Игра
проверяет его при вставке и незнакомые блоки пропускает. Как устроена логика на лучах — в [docs/logic.md](../logic.md).

## Двери и замки

### 1. Дверь только днём

![Дверь только днём](img/day_door.png)

Встал на плитку — дверь открыта. Ночью она не откроется никому.

**Зачем.** Вход в базу, который сам запирается на ночь: тени не войдут, даже если встанут на плитку.

**Нужно.** Дверь на луче × 2, огонёк × 1, нажимная плитка × 1, датчик × 1.

**Как работает.**

1. Огонёк светит в дверь сквозь плитку и датчик.
2. Датчик: E — режим «ДЕНЬ».
3. Днём встал на плитку — открыто. Ночью датчик гасит луч.
4. Хочешь наоборот — поставь датчику режим «НОЧЬ».

**Код.**

```
murschema1:H4sIAAAAAAAACoVRvU4CQRB-lc3UKwFNKOjpTSwJBeh1KInQGZMDijORaDRYYmcstDjBU3LAkfAEM6_Ak_jNruJhY-6S25355vuZu6AGVYhTjqXPMc854ylZalKlVivakn_qtnaAb9md65aOtVu2RUsn7fY54GT3SniB0xmqnjYDXy664X0tHrYa3WAHq5x0FJx1HAeP-IHH_KpDrq1yfwUg3lK_99Lzfg0vOTa8gvMZKqkMzCYcGX7nCScSytBw5uqhXOtEwUAjk0iGcoOWn15ysoWhlkgf9Ldan2EzGS9kUICJDmITP_JU5-SOUyM9J9NXbcOTvCxaKS4Zf6qHvD-eKQ77lkj5Cz779l4xVRcBVhL-QGVh1i8_y1nPv-Gqv4Dkf3vIh892w-c8GGSK4djFmMtAIifzpGDkudII4EeaN5RCZfX0Kxy9g4licpQwsJtgjM09-wT4i139i6PfbcEdhIe6bqVx8ejyC_PwVDeeAgAA
```

### 2. Дверь для двоих

![Дверь для двоих](img/two_cats.png)

Дверь открывается, только когда на обеих плитках стоит по котику.

**Зачем.** Вход, который не открыть в одиночку: для игры вдвоём и для общих кладовых на сервере.

**Нужно.** Дверь на луче × 2, огонёк × 1, нажимная плитка × 2.

**Как работает.**

1. Огонёк светит в дверь сквозь две плитки подряд.
2. Плитки далеко друг от друга — одному не дотянуться.
3. Оба встали — луч прошёл, дверь открыта.
4. Две плитки подряд — это «И»: нужна и первая, и вторая.

**Код.**

```
murschema1:H4sIAAAAAAAACn1RwUrDQBT8lWXPq7SChfbu3XvpodXeKgXtTYTaUBSsFKEHT_UDvMQ00ZDYFfoFs7_QL3HertZaRBKym9k382b2Xeq2bmgUiN0IMUpYLLTRHd1oNiumGp6WaR5wPfza17jW_b5l9IlU1k3F6NN-_5xUbfaqfFknfH101ukGuLIR0se99qD7q7b2NyxtdoXZtCeeZ0iQuaGbKFiaL7i9IxQTHLlrNzWKqEXpJoxnlXywQIpYYSkfixdkyN1Y4YPBc9HgNYwVyUIkICeBSSRni2ifRi4YWWNOMYule0BBhvcyCpxEscu3Nx4V_LF4E6Me3-6X-xZIWTtFKup42j5M_VCykECqIix83s0fo6yHM4mTMpfFu4skYCZc1lF26SKuE7kT32DO4Myf-JwinweFknU39OOGJN4yWGm2k_zcstC80uz_OF7W3cttqtUzHldlQ4kbvIYJ-GqKy9RkXgIkUk0oFrMc9WBn1CltToMtGdFYX30CtVx2nsMCAAA
```

### 3. Замок с ловушкой

![Замок с ловушкой](img/trap_lock.png)

Дверь открывают два верных рычага. Третий — ловушка: включил — заперто.

**Зачем.** Кодовый замок, который не открыть, включив всё подряд: лишний рычаг запирает дверь.

**Нужно.** Огонёк × 4, рычаг × 3, дверь на луче × 2, заслонка × 3.

**Как работает.**

1. Главный огонёк светит в дверь через три заслонки.
2. Две заслонки — «ДА», третья — «НЕ» (E меняет режим).
3. Над каждой — огонёк носиком вниз и рычаг.
4. Открыто, когда включены первые два рычага и выключен третий.

**Код.**

```
murschema1:H4sIAAAAAAAACnVSTUsCURT9K4-3KngN40eC7t21aykusoQWhVDWJgIzwkDJIqNVLdq2GfxIm3Em8Bfc9xf6JZ37nk5jGipzvR_nnHvuXMg9WZDkk6eb5FFAEQ2kkhVZKJVclVEp_pVVKY1nJo5TKs0fxFnE2TjOqO15Tw7PvInLSu4zWlq5ShaPK9UT4EuGMCNrkrl1SSaVO9XzeXIrhe-cf006tz6dh1J5UKstZ3nPBJ8bLyx3D8_qdZOmHt0vStn_S7k_pRd64pJruDMr3PDmiO3vUZ9GuqE7giLcwUfYRsrTd7opaMihsC0U6ra-EdygWzjYgDxH0BsKIwxO6FN8N3rC3LGvr_UtX7bAsz4FQGuhJbAtY0x_GdYmRQ5EneJKkh4x66EfPADj1wG_UD-QL_SV0QAaVtW3wqxsALO4EY2FbiKYGHwMsJAQ5BPHOoWBlZLRM3tnH2eBsgCg0R3dXZTg4ywQG0VBU5CEussNwjB-YKXppmPd9mgoeGVkh4Cfu5FcApQRyCfoimjKzoT4MxaQ8WuqQXtdXIINUsIMDADrJe1kMW1hjYTjbV7P3it5IkY31cRYvCdfzZF4Fer8KjxjYgomtnv5jlhHXv4AQl_OYbADAAA
```

### 4. Ворота базы

![Ворота базы](img/base_gate.png)

Днём ворота открыты. Подошёл враг или наступила ночь — закрываются сами.

**Зачем.** База, которую не нужно запирать руками: гости заходят днём, тени упираются в закрытые ворота.

**Нужно.** Огонёк × 2, датчик × 2, дверь на луче × 2, заслонка × 1.

**Как работает.**

1. Огонёк → датчик «ДЕНЬ» → заслонка «НЕ» → дверь.
2. Над заслонкой — огонёк и датчик «ВРАГ»: он её закрывает.
3. Днём без врагов луч доходит до двери.
4. Створка — до восьми дверей подряд.

**Код.**

```
murschema1:H4sIAAAAAAAACmVRS04CURC8ystbDxNAExP2noAlcSFK4kIlEVwZEz5RTCCiCEt_a10MAgEZGRNOUH0FT2L1G0CCi8nMdFd3VVdd2H2bsZgikBoChIgwsJ7N20wul_TSXkqfPS-X5ntr8b3N94773vPsgSK3vaRnd0_yhTPOWh1ysJRns4XTUlGr6OAFd3iwHEzolh1tHxaL8UgiFVeVc21TckW-tqmLHh7xrt3EUo_NHp2Xy26KvZ72ko4k_Y-Eoo_15i5mco8vgw9EUuFDA4x7TaUiTalJ0zd4piNDVm-IDYklMsDAYEKvJgYzGlcltI5vVwq0FElDWuan0jUYE-3WkSWQWyKr0jZSZfkLE5-ySjTQ4gkDEqmgqfm57hhyMhFpcOnUzN-WN8_DuDtWWpfWTLNTBK9edockG5G05cd2BBhujkT4jAVGa8R60AbvIrV5mFHozHDv_cZVLNX8OJeFoX2MMF55xbkPg1Dq0jDOyitn6URq7nclN7YDrwwgTkQPcxodSmtVaaltfyMjnkHnuY9q2hj6lumWNd3Oeqh96hhL017-AoZWKXDvAgAA
```

### 5. Ночной пропуск

![Ночной пропуск](img/night_pass.png)

Днём дверь открыта всем. Ночью — только тому, кто знает про рычаг.

**Зачем.** Вход для своих: гости заходят днём, а ночью дверь слушается только спрятанного рычага.

**Нужно.** Огонёк × 2, рычаг × 1, дверь на луче × 2, датчик × 1, нейрон × 1.

**Как работает.**

1. Нейрон — «ИЛИ»: датчик «ДЕНЬ» слева, рычаг сверху, порог 1.
2. Хватает одного входа — дверь открыта.
3. Рычаг спрячь внутри дома.
4. Порог 2 — дверь откроется только днём и только с рычагом.

**Код.**

```
murschema1:H4sIAAAAAAAACnVRzUoCURR-lctdX8WZJNN9u2jTUlxkza4UstpEMCoikSSBgRBRG1e1GMYknXFG8AnOfQWfpO9cpxgLwZm5nnO_n_OdG3ksS5IC8nSLPAopprFUsipL5XJO2crip6LKeXwLeGyc8VY7pl5R8oRv5lVOyf3zqnMBrGSQgVhKHjjXSTFj4Ydygcun9fpmlbVSDDkjykLyyKk1zGUa0BO90Ad3Mz-e5KFzdVGvob26G1kGmN8tFPeKRsn-pwTHZzzwgCL9SHNBn-TTRLu6JyhGBAGO9xyFIF83aULzrIBorLu6px_Eyh0IdGMKdQ-hxes_c91WAlCcBX1RhCAnuiVooV2-woxd1MZZGGkgLwnGCc24S5HhXL7TkJ5puAxLbAnLAGJKATeSsZehgKEQQJ88lWLl8nqGjvGxgFtmHguLBWnEALNdYyoGf8RtNuvrjil4xsXWMAzPW1oQo-k-hwIORNmGYZemzIA4EsDrrxF7Gz26MKWbur8ZK3tc72f6J-9manLWykqs9JJXarZkRpsl0ePdhtdA3n4DrNcZ2ecCAAA
```

## Свет и сигналы

### 6. Ночной фонарь

![Ночной фонарь](img/night_lamp.png)

Лампа сама загорается ночью и гаснет на рассвете.

**Зачем.** Свет у входа и вдоль дорожек, о котором не надо помнить. Днём огонёк не тратит уголь.

**Нужно.** Огонёк × 1, датчик × 1, цветная лампа × 1.

**Как работает.**

1. Огонёк → датчик → цветная лампа.
2. Датчик: E — режим «НОЧЬ».
3. Ночью огоньку нужен уголь: поставь рядом сундук с углём.
4. Лампа светит слабо: теней она не гонит.

**Код.**

```
murschema1:H4sIAAAAAAAAClVRMU_CYBD9K5ebCwHdurO5ORIGMMSYABpxMyYFDCyNRMNmdHXQoQJVbGlN-AV3f4Ff4ruvoHFo-917d_fe93rNTfZZEol0KJGkksuCPW6xX69XvYp3YE-j4fGJIRVUXOu22pfoYUd5ro2P273-uaHyJM_yIm_sVb1SFfSho89Oe83OUbN74QZLjsPWjok_Qngt3xKRDtwxIvnEYSG5BvjGOtSBTkkyABMN9Y5kRaAj9GdGG4XpwBBgc8MkLkOrD9sMR9glmd5LQtvxA8nS7qsTWe0AHe-GsMeU0r0l2yGzv26farQNZqYVyweQNW1e93fepOUigV-b-U44lERHcKkjDMWSEQ7GpBr6BJ0cvi3_uYZYrVMYzLEa6AiWlngnKIqpFNdYO6F_wRX-VwgDhfl_l9wny8Eyki8zYylZRYUt6y4zfsOV_QZn2zJGr94W3fAS8s0PYfBRVCUCAAA
```

### 7. Сирена

![Сирена](img/siren.png)

Враг рядом — лампа мигает красным и котик мяукает, пока враг не уйдёт.

**Зачем.** Сторож у ворот: слышно и видно издалека, что идут тени.

**Нужно.** Огонёк × 1, датчик × 1, мигалка × 1, мяу-пианино × 1, цветная лампа × 1.

**Как работает.**

1. Огонёк → датчик «ВРАГ» → мигалка → пианино → лампа.
2. Мигалка рвёт луч на вспышки: каждая — «мяу» и свет.
3. ПКМ по мигалке — чаще или реже.
4. Датчик видит врага на 8 клеток.

**Код.**

```
murschema1:H4sIAAAAAAAAClWRTUtCURCG_8rhrI-ilhEug3YtgpbS4hoSkllkuwj8gD5wYZqLiOhj3eai3bh59Qr-gpm_4C_pnbkaubjImXnnnecdr6xnC5bG5HOLfIooppF1tmQLxeKGy7hNfNnDQ2ePpJLBy-6elsoX0FhtuWJWigflWv1MqtSnd3qgR-tyLiXtnLR3qpXaiU5lXN5w07ps0pUddr_i1c5k9oOerNtKOnm1rRzXvOqed3quC1M6BZqqQPe5AeSR4QZ36QvkE7NoDAxC-DShGfkGPyGN8Ay4ZWgsem7SlDuQUogKxYgd0hhK7nJb7iBaZzAey8vQcLmFphQYSH7oi3vcSgOojptYesWGGKY92Cxu-gYoOCbfqu_8c3WQeZR0V0iR2mtphpIP_xBfnJT-MsgeelmbAdBQEKDiNt8KmXI2acYdvoMmLBiN8q0sXT0LSDQjOBAd4qEkVfs3eqYXjbyOF-ggkvh8jwc6kYw2KIBzoKODf1nhGGJhKGTLqwmY0G0LTyQL5axpi7_wUv7CD6jFDhp7_QsqNicDjAIAAA
```

### 8. Тревога с любой стороны

![Тревога с любой стороны](img/alarm_any.png)

Два датчика смотрят влево и вправо. Враг с любой стороны — «мяу» и салют.

**Зачем.** Одна сигнализация на всю базу: датчики стоят в 11 клетках слева и справа и вместе видят на 19 клеток в каждую сторону.

**Нужно.** Зеркало × 1, датчик × 2, огонёк × 2, нейрон × 1, мяу-пианино × 1, салютница × 1.

**Как работает.**

1. Левый датчик светит нейрону в бок, правый — через зеркало сверху.
2. Нейрон — «ИЛИ»: оба веса +1, порог 1.
3. Пианино пропускает луч дальше — в салютницу.
4. Порог 2 — тревога, только если враги с двух сторон сразу.

**Код.**

```
murschema1:H4sIAAAAAAAACn1SzW4SURh9lZu79ZYwU0TLvrtqTLokLICQ2MRCAu2qMUFIi6ZGDbIgMQZr4srNMHTCz9Ax4Qm--wp9Es-5M1hc6ILL_f7OOd-5c6GruqRlJYHtSSCxJDLTRtd0qVz2jG88d1RM2dvnpYDDr1SMrrsG3-SNfnbSbrfaGNKI9tjr7zN_3Gh2XF6G8k0-yWeN4bReYP3wtNZIx1KGPP53kvmUlsl_I0EB6s8b5-1WE_X7dz88N1koPjl4erCVrV-cVJstzt_IWJtiNvuYpaPqebP-MuPc81jCeq9oykhCCZTc0hs7kAVdUvaNrCVBoms_2p5CSywRzkTJgtEv24WPiHNKhu4-w4yS2H6QKdxdIoLVCUqJ3Nlrdd8dqc1PWQOuv4mJAoqA_baXg6oOnNbyhST2GuO7etgaSgS8BbXcoWmZAfchRjnGlVFbVQ6AhBiPkIpkrmTurqv09beIXXtp-6SXrw-gW61jyBlv4pJCckqLOAHR6pFHrmy5mfIcwARKA2hb4JekUhKcfUyQNKLyGOHArYbre_tWIseFFR7MIIS9ylRN_pD46UI9t07IlARG0WJCgQKcVBe790lfxJlMuhC8l3-9CAP2zEmEL-GMX8L3XfD_Pqd-_Ru1dCTdUgMAAA
```

### 9. Светофор

![Светофор](img/traffic.png)

Красная и зелёная лампы горят по очереди, по две секунды.

**Зачем.** Светофор на спуске с горки или у узкого моста: едем на зелёный. Показывает, как из «да» сделать «нет».

**Нужно.** Огонёк × 3, мигалка × 1, цветная лампа × 2, заслонка × 1.

**Как работает.**

1. Верхний ряд: огонёк → мигалка → красная лампа.
2. Сквозь ту же мигалку сверху вниз идёт второй луч — в бок заслонки «НЕ».
3. Нижний ряд: огонёк → заслонка → зелёная лампа.
4. Мигалка горит — красный. Погасла — заслонка открыта, зелёный.

**Код.**

```
murschema1:H4sIAAAAAAAACoVSPUsDQRT8K8vWa8iHVUrBzs5SUkQRFaOIxkqEmPhRRAgRbUQRa5vzTMzlYiL4C-b9BX-J83ZjSESR4453s_tm5s3ukS3bokWKSOqIMMAIL9bZVVtcWcm6XHhKjnWBVcHlWed9FXCt83xypZKza9qVd1lnF3dW1_fJYyftuWkwO-m1C5Wt3W0Ps9HIiSX1nK7O6-ry1sZuubJU3tnzfXO5sKZuZuiCLYLLm4fVqodxjxtdynquwh9cdF3RAG6lxghOMOS3ZZAY9NDFQNrfyIDpvOFdmgYvGElNWlI3eMfI8O8CXfZ30UHixmAHMbqch2gqDbJ0pJmh8AEzsrjSBjkjnKBvlA2dotHw-Q6pmprP8ytDxYSQngtPKEDprNOxL0RKjkfui0nRk0sjdWkYvNLFNA0xNsdBXzfE3kSPM9NiW4eKeRU4IWn65JeGXJjP2jVxg2eCqWajDvSyDCmYmI8nTftjkAm5J1T9b7JZiugb_C3z8Wx3M1mEU0BCw97cJBZpop8xePCSQSMKW35KkqCufdLUu--m5D2H5d2o6t149HFpJqeqaY-_AM5qlnk1AwAA
```

### 10. Радужная лампа

![Радужная лампа](img/rainbow.png)

Лампа сама меняет цвет: красный, жёлтый, белый, голубой, синий…

**Зачем.** Гирлянда для дома и праздника. Показывает, как три цвета луча складываются в остальные.

**Нужно.** Огонёк × 3, мигалка × 3, смеситель × 1, цветная лампа × 1.

**Как работает.**

1. Три огонька — красный, зелёный и синий — светят в смеситель с трёх сторон.
2. Перед каждым — мигалка: 0,5 с, 1 с и 2 с.
3. Смеситель складывает то, что горит сейчас.
4. Красный и зелёный — жёлтый, все три — белый.

**Код.**

```
murschema1:H4sIAAAAAAAACm1Su04CURD9lZtbX8zuAhZbmthpZUkowBhDBGLUwsSYLBClkISQWGnho7DG5SGwLP7C3F_gSzwzi7A-irv3zuOcOTOzV7qkfU0z6tsm9SmiBQ200WXtFwqO8YzLp2gKOdx5HK9YNPqQoznjGL1bKx-dIV9zoqS5Ru9UK_UTcbvGUbahgcswCROmII4we-zcQByTF4ibQLiu3q9criHi3WbvQeW4XqrulWqnEsqsEdk0n7eSkP2O5tISsibHDVV5Bo_of06f1Ee-PPsKnxHFtksj21T2lkJ--IpmNsDAGgjd0dQoGtseRba5st4BilbvAQYa2RZ8C7aBmVCMM10Gb1BwjklqegXdRPHocWLb4XWoZXD_t9CHUPcSWwG0IRQATNFouxBMIdtogZOwXoZ24FKIB7Znb_CGe4EaKLsFOfSE5ACJQ8UaaExDFJonWuaoMpB_BCFfJYsyymVGKPFwC8fLPyUBiQBlthC3jBOVMZA23zInHgL7G0BNbZv7Fr6H9Ay40q8piLifGwiZRNpEusTXO9nS2PcF7_tZBLXQZAz-rhKF8gPo6y9cQJDlFwMAAA
```

## Музыка и подарки

### 11. Джингл белс

![Джингл белс](img/jingle.png)

Нажал кнопку — одиннадцать котиков поют «Джингл белс».

**Зачем.** Новогодняя мелодия по кнопке. Ноты и паузы меняются ПКМ: из той же цепочки получится любая песенка.

**Нужно.** Огонёк × 1, кнопка × 1, мяу-пианино × 11, задержка × 10.

**Как работает.**

1. Огонёк → кнопка → пианино → задержка → пианино… в один ряд.
2. Ноты: ми ми ми, ми ми ми, ми соль до ре ми.
3. Задержка — длина ноты: 0,3 с короткая, 0,5 с длинная.
4. Вместо кнопки поставь плитку — песенка встретит гостя.

**Код.**

```
murschema1:H4sIAAAAAAAACn1Uy0oDQRD8lWHOo2Q28ZWj6N17yCGKB8EHaDyICLsRclEURVHwgV686GE1G10SdwP5gp5fyJdYPRMfkexCyDLVXd091bW7L2uyLKlDoWlQSF1KqSWVXJblSlXJFTwqBVVQcnFjeXUbAYmDV1UVzeD8br2-tWnRCY0fcI_xpbXa5hZguqVrqTwXKXJkYXW9todIQRWFCX5ipUzWVA5rOpM1M8qasqyii81msuZyeulCJk3rPF62ILqYM6XOlkTnaaJHRXmke7qhF6lKw_BMHndUmgu65227UJ423qg2D3Qp1bcd8rTxsrSB89bZlXdw5Du7UsCgCazZo445FAP_QuAQUQwwQTwyTfavOea8FEaO-UlvAoTUnJiG6D_jOu-W0OJyr9Smrgn63Ul03oHLJYRqgZOYM-qIQfP8T0sKHdADPwTIVVIHfXB3ahsfxcfnDfwnwZMM5xXGN6cUcVtcD7Oao7KgT4p__9T4swlQo8t3jNAdHdsWt5Wu_o_BCkV4m3mEUPAcrpPbgJPJt1Lxm3-qhLPfLylh2NY-R5e2CZCa_tUkduIG9rPxxmP1mMoVv1fUYx6ETuxMSEIyz80Lwk5YbwuhDzZe542PW5I8-ALJlZNCpQQAAA
```

### 12. Утренний подарок

![Утренний подарок](img/morning_gift.png)

Каждое утро раздатчик выдаёт одну вещь из сундука.

**Зачем.** Будильник с пирогом: проснулся — у лежанки лежит яблоко. Или фонарь тому, кто идёт в шахту.

**Нужно.** Сундук × 1, огонёк × 1, датчик × 1, раздатчик × 1.

**Как работает.**

1. Огонёк → датчик «ДЕНЬ» → раздатчик, над ним сундук.
2. Луч зажигается на рассвете — раздатчик бросает одну вещь.
3. Положи в сундук яблоки, пироги или фонари.
4. ПКМ по раздатчику — куда бросать.

**Код.**

```
murschema1:H4sIAAAAAAAACm1Ry04CQRD8lcmcBwPKiav6BR4JBzEkmviKy82YwGIkRhOCwQu-Dh71sMgiKwgmfEH1L_AlVo9KJJDd7Mx2V1dVd5_abZuzGCCSEBGGGKNrnS3aXD6fdpmfp-DyqzzX_L3g7I5msy7t7PpuKSgTb10qw5dALbKbB8XSiQ-nZ9V2q3QYHGkULdziAa-a9TVZTW_sBcdEzOpSXmpf3bXp7B0xvfWM1CSUCsaGnwh9Rulc6kgwMHiTKx9oSmiIjjGSGqPoyaVcG2L6RqpSwwgxv2x6hWIBu7F4RJcVI2mSZ3pxY-aIJy9_nidDn10Ud4asEWI9EnzO6agK7ui8blikvSRUi2grJKzhKz0l_6rebshOp5XW0iY72j5xvn6xTS_2xLDukkpMzJkx0kDHJwdI6PoLiRLSUKITGvKQcx0FNStIfunauFfosrFTW63qRcP_DBJBO9xiWbf47BfXI7FO6MPTeR5VH9izb2OakxWLAgAA
```

## Память и счёт

### 13. Каждому четвёртому — салют

![Каждому четвёртому — салют](img/every_fourth.png)

Плитка считает гостей: первому, пятому, девятому — салют.

**Зачем.** Счётчик на двух защёлках. Каждая делит счёт пополам: одна — «каждый второй», две — «каждый четвёртый».

**Нужно.** Огонёк × 1, нажимная плитка × 1, защёлка × 2, салютница × 1.

**Как работает.**

1. Огонёк → плитка → защёлка → защёлка → салютница.
2. Защёлка переключается на каждый шаг: горит через раз.
3. Вторая переключается, когда загорается первая.
4. Три защёлки — каждый восьмой.

**Код.**

```
murschema1:H4sIAAAAAAAACn1Ry0rDUBD9lcusr6VVEcnenQv3pYs0FLqoLrSuRIgRWkWxtAiCCwW_IDStfddfmPsL_RLP3JuQBqyQkMyZmTPnzNyQTx7xnGMTccwLXnNCmurkVatlXdYVeWu6uo_vgf2vaQqyLJ2c1xuXqKetMjpr-e2GBfcqeAAfCnzqt4NmAT76Gz528PVF0EzJXQaTWyL2EzKnkAvRytyZrg1iHptIccJrQBGPeeYp_gEY8hCmluZeIzY95LJohKphjqhN-Ao-2YJ5MVEJk69glPhDWHll-jxXm85AaHMBFphgfY_IL_6Dcmpeob3DsYzgt0JhKnmMQEq7zhcs9RS6kEcRf_PIPPFMmQcEiedchyJJocP1TxQ-MU_sjIF4lFhodk7Qwo77YzGxNZDybknIFgoiS_wlY4tmp3aPBZ1yAfQ_8xL0sxLhkG055LurSddvpUe4SN-EO25Ct7961JWVsAIAAA
```

### 14. Двоичный отсчёт

![Двоичный отсчёт](img/binary.png)

Три лампы считают от семи до нуля: верхняя — четвёрки, средняя — двойки, нижняя — единицы.

**Зачем.** Счёт, каким считают компьютеры: каждая следующая лампа мигает вдвое реже. Сложи горящие — получишь число.

**Нужно.** Огонёк × 3, мигалка × 3, цветная лампа × 3.

**Как работает.**

1. Три ряда: огонёк → мигалка → лампа.
2. Мигалки: 2 с, 1 с и 0,5 с (ПКМ меняет).
3. Горит верхняя — прибавь 4, средняя — 2, нижняя — 1.
4. Все три — семь. Дальше 6, 5, 4… до нуля и снова.

**Код.**

```
murschema1:H4sIAAAAAAAACn2Sz0oCURTGX-VwVwW3cG5jC5dBu3YtxYVFRGQR1S6CyegPKInmKoSgRetpyhitsVc45xV8kr5zVRjBQma4c_787jnf54WpmpLhIcdS55i_eMTvxpodUyqXC7ZgA30qtqwn_Tl_dnqyYaVize6s0mwe7eydotdMW5wGN2oHx4c-jE-SK2PX7IpmQ81uH-wfV2tb1aMT37cSTHJ62RzOeVyQxwVTnJvhgn9wbh4XepzL4wq26HHBDOf-wGHlmir2IhGnBMFi_uYfaaBb7jhVFeVB6sQjvOSK-0ij7oNHxJlc85e0SsQJ9yWSG0Ra0qJx1CU099GcSBvgIadWgRHaP3JF-Ejg0GBSwBmn_JlPa3WqYbmVxiqmPoM7s1lxYQv5GNfDZDyZtHlI49sO6YwIqf_4J0xC0804Vg73cgVpiRymsxTgTSBPxKMlfuYn7imtr1PpQsu--xFqRCrOos2hHnL8BnoiTQoXbu4WrBt4dkdFJqn7Hb2SXnRprhJ3dWJpyj0q1i0VLYXj6HXeDV0ALRkESXRZGHyuBne91Cl8yaTBA2-oegyD6ubyF98fpqk4AwAA
```

### 15. Проходной выключатель

![Проходной выключатель](img/hall_switch.png)

Лампу включает и выключает любой из двух рычагов — как свет в длинном коридоре.

**Зачем.** Свет, которым управляют с двух концов тоннеля. Это «исключающее ИЛИ»: горит, когда включён ровно один рычаг.

**Нужно.** Огонёк × 4, рычаг × 2, заслонка × 2, зеркало × 2, цветная лампа × 1.

**Как работает.**

1. Рычаг пропускает два луча: по ряду и по столбцу.
2. Луч рычага A идёт в лампу через заслонку «НЕ», которую держит рычаг B.
3. И наоборот: луч B — через заслонку, которую держит A.
4. Зеркала сводят оба луча в одну лампу.

**Код.**

```
murschema1:H4sIAAAAAAAACn1TS0sCURT-K5e7voXa5MJdQTtbuRQXFlGBPTBrE4EPrEVRBEVBRO3bjK-0GZ2gX3DuX-iX9J3jjE4vGWGO5_F933nMsS7qjCaPXFsnl3wKqKONXtOZfD5lEiZlkiZVMPnQMkmxHdiO2I5Jw1qUnJThZ2FiL4T5Dt6LYheMXo-Q9crO2kYZXDpGEXMmpJZxdHbjKHTOJfELIXVu67BSkQA90i1XJBBKc2h1u1zei8ClIg05Ore9uVssZYs7-9_QuKE_mJ3_KBwO_RbFk4gzJyKt6Tg6zwdzKPHYHzDyIb3bhqI2duDbS3sGV8_WFQ3gs-c_vfhDLSzpDQnUV9RFUsM2la3ac8nqINhWn9UbxUslT9kasKW2zek-6kZ4AhpyRmCrcHTl3ZuHwAPsR9NzhKagropkaASQF8kALbmspsFpGWRRwBquqMvNDEJHDUcVgLJlT22D0emBK-JqXbXErXTtdSjRn8wEGT2WxX32caA1Oc8ReYh9vPBCPnwzbqLODQD6kqVx0SsNgDflUctCf69Q7wKlJR2jMBN2oZZlaDM4Z1MtCf6deDz5ktzx6AP0dsW9Mel0ZtIrYjTigU2ante4jQrfxpPoa45zxhv_dg8Q0oN9oU--AJHHP1bEAwAA
```

### 16. Память с двумя кнопками

![Память с двумя кнопками](img/set_reset.png)

Одна кнопка включает лампу, другая выключает. Нейрон помнит, какую нажали последней.

**Зачем.** Кнопки «ВКЛ» и «ВЫКЛ» в разных местах: открыть ворота у входа, закрыть из дома. Так устроена ячейка памяти.

**Нужно.** Зеркало × 2, огонёк × 4, кнопка × 2, нейрон × 1, смеситель × 1, призма × 1, цветное стекло × 1, цветная лампа × 1.

**Как работает.**

1. Выход нейрона возвращается в его же верхнюю грань — он держит сам себя.
2. Левая кнопка — «запомнить» (+1), нижняя — «забыть» (−2).
3. Смеситель и призма делят выход на два луча: в лампу и обратно.
4. Зелёное стекло гасит лишний луч призмы.

**Код.**

```
murschema1:H4sIAAAAAAAACq1UTWsTURT9K4-3svgaMslk2mapiBsVwWXpIpUggaSRSQqCCPmg2JLSYBFciIoLV26mSUanSSaF_oL7_kJ-iefemYRpsa5cPN6d8-4759z7LvNWV3RZ05QC26OAZrSgsTZ6X5d3d_OmaBxee2bXxV7CKiD2gHqmILgH1DOucREXcF5M8z3sW7z-EW9j30nzOd4Gb2EdJ5z_LycPp_kU_3vsYndR193xntEvuTOM6Kc132_6aJbG16aTkmVhJ4G5X_pRY7-6Qhnk5mbAvIDcQf3gsN1uHgi6mTJw9_Wz6qEv-PLkhyM3XG9rp7TqKoTfVG_ZAfrcr7UaWdQR5YfNetN_XK-0WiuhpFL3Dv1S1mxx_fQ3wKTPAF_UXh1U6k8qjdcZFvSuzqP2lSYUU6AwczGm7YpnT9EI28ye2fcYwtD2FCYxoDld2b5RNLEd26cxZnSITDu4mZtT9IVCurQd0MUKjAvcjCmyPcMqAU1t354pVqVfMuSRZNkuwlDs4HoOXlt4XE3ndmCPQDJRyUlCnLhc0G846MDKSaJuu2JKIXFMCwWBkPNCWD6iGC4hPOYL-DhVy85HlbiccAqy4VLBCIrlLaQLO2Qn9BnxKKk42ygmuP4JE0G2Tnt6PVP37jsbhi1HoI3tEFcz2RcoKs1bHp8XNkTkOwhCyIICcjMYlNbAWIRLcy55IgdDfpJRti9yNOJthu7iKcrShfWzCdMCsh35taACUfwkdB-kohAVi_CU_ztKHli8ME1kj6WUy1QgY8sOchrT1OZp-sZ6bA_ebVc8YVTmt9oGS5F-9weD25yg7AQAAA
```

### 17. Цветной регистр

![Цветной регистр](img/color_register.png)

Три кнопки записывают цвет, лампа его помнит: жёлтый, голубой, сиреневый, белый…

**Зачем.** Регистр — три ячейки памяти рядом. Каждая защёлка — «да» или «нет» своего цвета, вместе — восемь чисел, как три бита в компьютере.

**Нужно.** Огонёк × 3, кнопка × 3, защёлка × 3, смеситель × 1, цветная лампа × 1.

**Как работает.**

1. Три ряда: красный, зелёный и синий огонёк → кнопка → защёлка.
2. Защёлки светят в смеситель с трёх сторон, носик смесителя — в лампу.
3. Нажал кнопку — защёлка запомнила свой цвет и светит, пока не нажмёшь снова.
4. Лампа показывает смесь: восемь «чисел» — от тёмной до белой.

**Код.**

```
murschema1:H4sIAAAAAAAACnVSz0sbURD-Vx7v_CrZaBRyFHrTU48hhyilCv6ijSCIsNlQWzE0pAgexIsHL142G2Nskl3Bv2DmX8hf4jezm3TTRsjLezM7880338yprdmypSGFHFBII0qoZ53dsuVKZdktuxUcr-oqHu5i9i7hXsUpzb2rzm5LVskVnP24v_X5K3Cs81xRwzxn14_r9cMD9X7w8FN_0dmNWn17Z85dAGIOozCjsAhDaC7AEGZ2c_dkhqHeNfF-2v1yUNvbqO0f_ZOxshio9A731TxJaCUa7Imcd-zTs4GqMfR8wQ1jAHlf6JkbfEkR5P7FgeFzPPscOAPlQxojIDTUpx4lBu8EnhgpQdnQE3doxAGS_yAaAbCa1MUNmxuI8pEY40RZTBfvkbwn_j0YfsNwpszY5zY9UgjcIRwh8uMsa6BZndQ2EgtsYSFWooVjfB6ayfnvfIdh6kCXfCFUxbWEsnSd8yiadsxttE-R2GPYwj_Qyi24DL773OHveMOdgCKqghyKKZ3h_3ltM_GvBHGqJDe1_C2sJ9nsHFlupsFzZKcTykQXmJQtFJ4NyuRakNIuHZOmQ3v5k3JjkP-prWjJKJPi5u-MsywapNug2NOeuIW5RNpqH1At8_rAP2RzpNHXUco9kYQA5MdaAsN5lKXRoYu9ZLGMdVnG-4xuGqZr0tM9hMj27A3lTTVkAQQAAA
```

## Нейроны и сети

### 18. Замок-нейрон на три рычага

![Замок-нейрон на три рычага](img/neuron_lock.png)

Один нейрон вместо трёх заслонок: левый и нижний рычаги открывают, верхний — ловушка.

**Зачем.** Тот же замок с ловушкой, но код можно сменить без перестройки: открой окно нейрона и поменяй веса.

**Нужно.** Огонёк × 3, рычаг × 3, нейрон × 1, зеркало × 1, дверь на луче × 2.

**Как работает.**

1. Три рычага светят в три грани нейрона, носик — к зеркалу над дверью.
2. Нейрон уже выучен: слева и снизу +1, сверху −2, порог 2.
3. Свой код: E у нейрона — веса кнопками или уроками.
4. Рычаги высоко — поставь под ними пару блоков.

**Код.**

```
murschema1:H4sIAAAAAAAACm2Tz27TQBDGX2W1V7ZV7Pw5-N5b4QWiHCjNAQmIFNpeEFLsqGpRq1YgJE4gQOJunJg6buO8wuwr5En4vrEruVWlrNc7O_PNb2acD_aljayUkvpEUrmVShbW2QMbDYcdF7qAa-SGPex9rBDveLpuYx9gHzjcjkbOvmJUz3Wc3Xt7MJ5Cx1JAwwNn98cnjXEnwA9mZmj5dlSS8k_4ksC-GB9PJ-9g3376E2pAPwzCfrchsc9fT6eT-8RNWPcptQHNh5PJ4xy9Nk9X2VneY1cU-4Z9-yFLKWRtZC25rPwM7cMhkzvJfYyOVsYnfuY_-1MjN-hxrB1eY5WRwXsumb-QlZGCEoX80-fKIObCn2EgC95UUCppgnLqr3zimCOH5bTx386-GpXO_Nyfc5y7oH2PeVj5DayirZgacDA-8dc-gZRCMtECW0rJBwVJ6niuEFVIWecqWQ8ImEpu_ZwOqSwN-lGTXforIsj3VmP8HAXmhjUD8ww368hoT3JWxi7gxIpuoPgscPegKBSG7fmXECQbkFBvYULN8AsuFXtYYltGZs_UOC3-mplKMdOUOoGNst-x2AIIyD1X_8aq2j_bYyB2rA5VLUiSWP83mb_UIztAflXdYFgzsvzV0RAv27X4dI746XzTNDDvPPx4iNvMoz0z-_E_-SCgsqsDAAA
```

### 19. Голосование: двое из трёх

![Голосование: двое из трёх](img/vote.png)

Три рычага — три голоса. Дверь открывается, когда «за» хотя бы двое.

**Зачем.** Общие ворота на сервере: один не откроет, а большинство — да. Так голосуют и настоящие нейросети.

**Нужно.** Огонёк × 3, рычаг × 3, нейрон × 1, зеркало × 1, дверь на луче × 2.

**Как работает.**

1. Три рычага светят в три грани нейрона.
2. У каждого голоса вес +1, порог нейрона — 2.
3. Порог 3 — нужны все трое, порог 1 — хватит любого.
4. Вес +2 одному рычагу — у него два голоса.

**Код.**

```
murschema1:H4sIAAAAAAAACm1Ry04CQRD8lclcHQ37gAN3b-oPEA4-OJioJPi4GBNYQozRSHzcTTSevIyLKyrumvAF3b_Al1g9iwhKsrMzU9NdXV19rNd1WdMHWY7I0oAy6mmjN3S5UikY33iyqqYSYi9i-Tjjb4IxXsJeMnitVo3elKzQFIxe3t2oNcCjhcCle0av1I7G4KKHD7BUmIotOEqhnxMrCvRa7bBR3wM-Onv0XUIxCIrhjxK9ut1o1H8Kj9OCeWwlgbfq9b81wmk9gQldaPgvFM3uiG_33KQ3xU0-51PY1yOrRs1bxZHDcc_EUm6RXVJ0SzEliL1QgCL6kDRAFmDELe4ahTnAf3oBzfCJ-mSHA8Udieauomc-V3iLEZMsQcw-7J4rAfViR9rlSFH8KwebpVSOKSX0jmuGkxUyepDqll5RQTRkM-qVI2ypBQ8iv4BJZu8PjWvdd2R3k5DAoZRyG9SpdBCDMMk1oZEZPi93ryOuwKE3kT_gS3rOJTnq61yIDxMhNcX_k9tT_ePiSNq5OteJmGZnx6ExwgMZ4c0EzNwwYA8l5YnRCte-U8tX3NEn3_4_RUUxAwAA
```

### 20. Сумматор: 1 + 1 = 10

![Сумматор: 1 + 1 = 10](img/half_adder.png)

Два рычага — два числа. Лампа — единицы, зелёное стекло — «один в уме».

**Зачем.** Так считают компьютеры: в двоичном счёте 1 + 1 = 10. Два нейрона складывают два бита.

**Нужно.** Огонёк × 4, рычаг × 2, зеркало × 4, нейрон × 2, цветное стекло × 1, цветная лампа × 1.

**Как работает.**

1. Каждый рычаг кормит оба нейрона: по ряду и по столбцу.
2. Левый нейрон — «оба включены» (порог 2): это перенос.
3. Правый — сумма: рычаги по +1, перенос −2, порог 1.
4. Один рычаг — горит лампа. Оба — горит стекло, лампа гаснет.

**Код.**

```
murschema1:H4sIAAAAAAAACm1STW_TQBD9K6s9gbpEXsd2iyVOCHEpXDhGOaQoqiqlDXKAC0LKh0RBESBQTyAVceDExU1qSHFrpPyC2b-QX8KbqQ1OqRJLs29n3nszsy90R8eaflHqxpRSTgXNtdE7Om61PBMYy1_btCLjmQgnjn3Dv6bxEQeIQj4LHiAOypzyRuLI3Mbnt9tGP2ZmZtP39ne6CbR0jXYNrPhroCdgxOB293kJ3rL4A7bC8GAvSfoVheDcxxpHZfAajojhh91nSf8A-OrNN18KwmYz9EPcb_H93X6vn9zvdQaDqpZdWdH5X57bvwa2PNA1KSuTCMJw0_Mv21kv9P4Wbhr9aG_3oNPb7uw_qfnHfHu8ziOaUarc0E3dIbY6x2E1PFJ0eokf0sKNsOu0oegz7s_pd5WRIWdBF0h45aZG0U8gufsApKBMuRFeSYbXgnci-cvvwKVC0Uy5CaiyZd6ApQH2rOkT2H_QqZvSWc2OAkPhhkheuLECwwnkIZHRGdACURoreCq45j3KJ4oWJcAOCuifwOCEhdBBRjNRqFP8syfkMzbt3kE_ows3XebqBvNJ7lz5N2Pl3jIzq2RAM-7YjUTgC85pKcGs8MCNnrPL2oxLhxvWXCFRq9cffQErPSu8x-XkaoORHcwlT0aTV9vBpo6lkysZ9Y2YWj7npFgyJuLGDY2H8ZQfxtfKOffqhrGyagPfHWU9_fIPqi5B1gwEAAA
```

### 21. Замок на девять рычагов

![Замок на девять рычагов](img/lock9.png)

Сеть из четырёх нейронов: три проверяют по три рычага, четвёртый — что все трое согласны.

**Зачем.** 512 сочетаний, верное одно. Первая настоящая сеть: слой находит части кода, следующий их складывает.

**Нужно.** Огонёк × 9, рычаг × 9, нейрон × 4, зеркало × 3, дверь на луче × 2.

**Как работает.**

1. Три нейрона сверху: у каждого рычаги слева, сверху и справа.
2. Верный рычаг — вес +1, лишний — −2, порог 2.
3. Нижний нейрон: три входа по +1, порог 3 — «И».
4. Код здесь: 101, потом 110, потом 011. Свой — веса в окне нейрона.

**Код.**

```
murschema1:H4sIAAAAAAAACnVTTW_TQBD9K6u9skTedRwnufcG_IEoBwo5IEEjBcoFITmpIopSUVEhgZA4gMSJi-U0bdI0RuovmP0L-SW8WTvEbTfKh9Yzb968N559J5_KtqQrSu2IUlpSTlOp5L5sdzpG8aeuTFd1Ypzi8qw5rLeZCJmGOxucG_iVqEg1y4cYEF3Hn-l2lXxWsAdK7r3a7w3QTypd4jxB7YVCgpKPem_L4EONr2PwhvUOeAArFepAOTAH72PZtnzSOxz0DxBff_xtWIuOjDZhE_nQX1a_3cK4FpGvb8NPEO_oG4aRCZFv-stavr7ab3iHY73LcmjiiC3rHZ611zRvhHz8YjDob15k6S-63SQsmrRaQeP_JlXrgrJJgGWTz_v9u-OKfV2Aju-hsYwvef9_0syO7ImgOV0K-8E9TWxiP9uxoBXNaGETXI0VfllbIJnQXNBfF8yATuyp_WRHCFG-SSM4AVVKU0pVSUoZKBMmp4VYJ18QRjAXiA9pVlTmfBjyRcR1THFa2UkNml_j1kj6VbSuakoZXqgY2yPIOxJ8oemCzh1LXpUyZ_AS1ZlTVSkURY5NpZzlnnTGWVYAvVsWJ91VDsUDrQQI5_YYUualrfXxmVFuGk7jVBjH9gOAixJWtbAdaWbHCJzDkxulI9-yhI785g99u1k6wu8MFnSJCmixJ22hg00J5krXQuO9V58DrWsC7zvD06LigztmAsErFnZnwDWJRXnDi_IV9q8ZJdzguS80n7rlqUwZWyHf_wOH12RjXAUAAA
```

## Простой компьютер

### 22. Сумматор на три числа

![Сумматор на три числа](img/full_adder.png)

Три рычага складываются: правая верхняя лампа — единицы, нижняя — двойки.

**Зачем.** Звено настоящего сумматора: третий рычаг — «один в уме» от соседнего разряда. Поставь такие звенья в ряд — получится калькулятор.

**Нужно.** Огонёк × 5, рычаг × 3, зеркало × 9, задержка × 1, нейрон × 3, цветная лампа × 2.

**Как работает.**

1. Нейрон слева — «хотя бы двое»: порог 2, это двойки.
2. Нейрон посреди — «ровно один» из верхнего и нижнего рычагов.
3. Правый прибавляет третий рычаг. Двойки у обоих — с минусом.
4. Раздвоители (E у зеркала) раздают один ответ троим.

**Код.**

```
murschema1:H4sIAAAAAAAACnVUyWobQRD9laZPCXSMZtVyjm9OLjkKHeQggkG2g7JACAEtOCaIRBdDTiEL5JSL1miUkcag_ED1L_hL8qqnJY2cMajp6uqqV69e1-itrMuKpD801F0aUkwJTaSSx7JSrfrKVWUst6aqJeXB9ozt8G7tQDkqwMmxdhErtUP4_a1dxGI7RF7R5nrYfWuXkFeyOCXElmxuiL2M5RobFQpcrlZT8ilTDFRBycPT40YLpKWtjcyss7AlJ48ar63zgYOfrSsfnbRa5xsE4-YGs-5C6mZF5MNGs_4GXuAK3dnegZmbB1VAh3tsNhLmsGFFdhB_P7s79rh43HjVOj_Dxc2Hn-lN4HmBv5H1VqJjtbyV6JhEPyz6ZS9lfVdAuWgCDNUnJ8_O6s2j-unzPb78OrllAevnCchPmKORw0N0VxEf45DznGH-c4Z5ZQPMXAbCAwQmqMmT_0O3KRK6rfv6Eh_AhIZ4VHwPMQ5T3acxvoxPuqs7elARdI3oofENBLYZ8i5opQd85IwlXQPgpn0laEZTimhFkX6v-0qwRb9trAmYAiChBWpFB6D1AvMs6QvyFiiS0Ip5xDiOLeL6F2oloIJaI93fAMzWMRPDDWdNhKuE_oiPOfmvwh64yejgYHhuCvDdGFSRnKT817HANs90i4wJB0TbnqwnIyJQTMWvqV7QcZGKF9HICBjrAfC6Au202cDFIgNwIOhqR17oHvMZYUX6wnDVHQGxwU_3IFNCS1PuG3Lntu0IoDMIGIl7hwZgzg3wPx2_1H1hmHGwed9tv4IlNs1ackBidMzLS56X77qHwkvzfwnJWYNhGgial6jKjzaU7_4BH2EEZFkFAAA
```

### 23. Цифра: от 0 до 3

![Цифра: от 0 до 3](img/digit.png)

Табло из семи палочек, как в часах. Два рычага — число от нуля до трёх.

**Зачем.** Счёт показывают цифрой, а не лампами: верхний рычаг — двойка, нижний — единица, вместе — три.

**Нужно.** Огонёк × 3, рычаг × 2, зеркало × 16, нейрон × 5, цветное стекло × 17, задержка × 3.

**Как работает.**

1. Палочка — два-три зелёных стекла, сквозь них идёт один луч.
2. Палочкой правит нейрон: он знает, в каких цифрах она горит.
3. Два столбика раздвоителей разносят рычаги по нейронам.
4. Правая верхняя палочка горит всегда — это просто огонёк.

**Код.**

```
murschema1:H4sIAAAAAAAACnVV3WoTQRR-lWWup2Unu9ns5lbFG_UFSi9ayYUQDaQqiAhtaixSpRQELwVBr7dNS9K02V74AjOv0Cfx-2Zm04bs0DQ5e77z851zZs5-FDuiK_Rcl2akS32tKz0RUuyK7tZWW7Zkhv_WtoScQ86trGJZSHy5J2fTsXICOfH6RCpFK3xbJ4lfqbxLTjlePqRLnwJy4RyU9J_aLpZteS_XwZAHPvdyAivPMqFvXCOetfNvwcdVVjCSWj7kfKgrS6BuL2X-UU5tDvhvb0vxkp1iFvHk9W5viN4Jn1JR-az33is3FD6eu3j-ajgcUP_vZ0uANIFsBaDW2qODTbFVU2zW3xi7HQIyAi9674aDNwDuvv6JLZIUSSctfKcCEVtrjjEd01ZGvEP80aA_GD7t7-zt1TRJPg9DRRjiBBqZpCuAwGg2XGVJKJQ9GgEsw2DDbkEsQ9oGEh2qQ10IQkUYUrwED45DsryD4nGvv_MBSkwhMgechj8TYSwjFkwUxDJc97BbEONND5ylvPks5UnqupiHuxiEijDEPRNgsgbE_p4UaxQTUuzkabveiY0GuVKZW2dF0_W2i6lBz825CsT1_lAqEEgFB-026Vo07K8-1_9vrP4zLv9Iz_QUjvpS3-hZpG_dO8EcQTGXEd8Teh7p8wiaEmalGW9G-oc-12Vk9s0x1XqCh7v9H7SZwcaGrcwo0gtzqK_NSaQvoDIjOJzCH3T2sESF_rVMNvcRYIjIGzQlmylYXJtTxDk2Y7DEKwu04FNKcp7DuNJT8w2ZkHnMYi6QApkrRJrpRQT3Q3PElCvZKn2FWpGkRIiZpYrIV1BUetGl-4LZF8AvzUiyAa4VNo35gp_P9GbOimYRmlCRtBnZZL5DZFwh6xnIzG3LEGRqq6xoy_qYuAYWCHJgTkDoQXPtWKoVitDfuKJ8DSW7fA6y-2aMdp3w8XalvfcEYWgHPgEPP7jv5Ok6UjnSrGvCVGj_fFPg4LzlwflbV951I47dbBPx6T9vr30XWQgAAA
```

### 24. Экран: пишет МИР

![Экран: пишет МИР](img/screen.png)

Включи рычаг — буквы загорятся по одной: М, И, Р.

**Зачем.** Экран из точек, как в телефоне: точка — стекло. Так можно написать любое слово.

**Нужно.** Огонёк × 1, рычаг × 1, зеркало × 5, цветное стекло × 36, задержка × 10.

**Как работает.**

1. Раздвоители делают из одного луча пять строк.
2. Где в букве точка — зелёное стекло, где пусто — пустая клетка.
3. Между буквами — столбик задержек: буква ждёт прошлую.
4. Задержка и подзаряжает луч: строка бывает любой длины.

**Код.**

```
murschema1:H4sIAAAAAAAACn1VwW4TMRT8FcvnbZX1btJNroC4wBdUPbQoB6SgSAlCQggpbQ4gBbUqILWHHvIDSNumaUJKkwM_8PwLfAkz3jXNAVtK0jyPZ-a92dT-oA91R8tKSnsipdzLWmY60Ue6s7-fNpJGkqb4MAcJq5RV6ivDyvgqY5X5KmeVV1VBlbZXKajS9ioFVdpepaBK26sUVGl7FUOVplcxVMm9iqFK5lUMec2aZ9i1MfVOwz5NVjsY9omq3pkQrPVbdNvzVU79ptcnHVXmd-bcWWnkYHgWPTPne5DoV8yTcepnb466AySsvTgXX3Tf1Ys7KV51N_rl68Ggz_XfF0Zz4tpCP-n3-oPnvcPh0JMoVYQh9yj1027v8D2WG0lT2WON9pyXyzZEbEWwIiJqGmGiSSNYpBlGGgglDXGaYWgvDBVhyP0fRKIMEyOtIOYwVkQM3e87FFcWwfBrDkRpQpxWGCrCkDspInmFiZFW0kgv7lCJ5BUkmjSCRRo1EA9kmYUDC0LuMI0EFiZmEawVwYqIoTsyg4PnW4Nz6p1q7Dw8dhByt0Zk7DCxFcGKiKg7__9LxInd47X4FRfjvT21n2Sp7MhO8KWUmfoz-q7k2o6B3tiJkgVXZY0dZ_bEHtszJRtZK9ylt_KAz58dJVeJkku8p7uwGeI60DIFbYEtN9iyxPU7x_W7VFjglxK2J0qWsnjUmVH03o7ZBiyc2xdMhD8jwCtKyzcKKLn51yEqiK9Bwi1f9b6ghT13onMngIUVb390OKsENvAhsK4oviw5HbfOUUDQeV6Bfie3dvxoWsovDENqpQLGNaZZVWnBAS3f0bWzxVFO5ZyDbziS_ezGPXUmF1s8TsKsNi4bKDJ7rJdsq86os5UMt1_bieur3nGKfvBomDdilwc72dV47m_53H_ICrxSHjq0WKINR7qSS5nqj38B6SFntDQJAAA
```

