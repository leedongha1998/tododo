class AppStrings {
  AppStrings._();

  static const appName = '투두두두';

  static const googleSignIn = '구글로 로그인';
  static const signInFailed = '로그인에 실패했습니다. 다시 시도해주세요.';
  static const supabaseNotConfigured = 'Supabase 설정이 필요합니다.\n--dart-define으로 SUPABASE_URL / SUPABASE_ANON_KEY를 전달해주세요.';

  static const logout = '로그아웃';
  static const addTodo = '할 일 추가';
  static const editTodo = '할 일 수정';
  static const todoInputHint = '할 일을 입력하세요';
  static const save = '저장';
  static const cancel = '취소';
  static const retry = '다시 시도';
  static const loading = '불러오는 중';
  // 잃는 것이 있는 화면을 떠날 때의 확인창 버튼 두 개.
  static const leave = '나가기';
  static const stay = '계속하기';
  static const delete = '삭제';
  static const emptyTodos = '아직 할 일이 없어요.\n오른쪽 아래 버튼으로 추가해보세요.';
  static const loadTodosFailed = '할 일을 불러오지 못했습니다.';
  static const saveTodoFailed = '저장에 실패했습니다. 다시 시도해주세요.';
  static const deleteTodoFailed = '삭제에 실패했습니다. 다시 시도해주세요.';

  // 개인 투두의 기한(todo-due-date). 대결의 "마감"(deadline)과 구분해 사용자에게는 "기한"으로만
  // 말한다. 기한은 선택 입력이고, 쓰지 않는 사용자의 화면에는 이 문구가 한 자도 나오지 않는다.
  static const todoDueLabel = '기한';
  static const todoDueAdd = '기한 추가';
  static const todoDueClear = '기한 지우기';
  // 목록 줄의 한 마디. 수량은 formatRemaining이 만든다. 값이 battleDeadlineLeft와 같지만
  // **따로 둔다** — 대결 문구를 고칠 때 투두 문구가 조용히 함께 바뀌지 않게 하려는 것이다.
  static String todoDueRemaining(String remaining) => '$remaining 남음';
  static String todoDuePassed(String passed) => '$passed 지남';
  // 지난 지 1분 미만. 지난 뒤의 초는 아무 행동도 바꾸지 않고, 기한과 지금이 같은 순간에
  // `0초 지남`이 나오는 것도 막는다.
  static const todoDueJustPassed = '방금 지남';
  // 대화상자에서 보여 주는 기한 값: `2026년 11월 12일 오후 6:00`.
  // 날짜를 확인하러 여는 자리이므로 줄여 쓰지 않고, 올해인지 아닌지로 서식을 나누지 않는다.
  static String todoDueValue({
    required int year,
    required int month,
    required int day,
    required bool isAm,
    required int hour12,
    required int minute,
  }) =>
      '$year년 $month월 $day일 ${isAm ? '오전' : '오후'} '
      '$hour12:${minute.toString().padLeft(2, '0')}';

  // 기한 알림(todo-due-date P1). **대결 알림과 다른 채널 이름**이어야 한다 — 앱 안에 알림 끄기
  // 설정을 두지 않는 대신 OS 알림 설정에서 기한 알림만 끌 수 있어야 하기 때문이다(오너 확정).
  // 채널 설명 문구는 만들지 않는다(선택 항목이고, spec에 없는 문구를 지어내지 않는다).
  static const todoDueAlarmChannel = '기한 알림';
  // 같은 할 일에 두 번 오므로 **제목으로 어느 시점인지 갈린다**. 본문은 할 일 제목이고 앱이
  // 자르지 않는다(spec). 알림 본문에 남은 시간·날짜를 적지 않는다.
  static const todoDueAlarmBeforeTitle = '1시간 뒤 기한이에요';
  static const todoDueAlarmAtTitle = '지금이 기한이에요';
  // 권한을 거부한 상태에서 기한을 정할 때 대화상자에 보이는 한 줄. 기한을 정하는 길은 막지
  // 않는다(입력·표시·정렬은 그대로 동작한다). **사전 안내 문구는 만들지 않는다**(오너 확정) —
  // OS 다이얼로그에 우리 문장을 끼울 자리가 없고, 앞에 하나 더 띄우면 두 번 묻는 모양이 된다.
  // `알림 설정 열기` 버튼도 두지 않는다(프로필의 notificationDisabledGuide가 길을 알려 준다).
  static const todoDueNotificationsOff = '알림이 꺼져 있어 기한 알림을 보낼 수 없어요.';

  // 개인 투두의 순서(todo-reorder). 사용자에게는 **"순서"**로만 말한다 — 대결의 "마감"·"판정"과
  // 섞이는 말이 아니다. 순서를 설명하는 안내 문구·빈 상태 문구를 새로 만들지 않는다(꾹 누르기는
  // 모바일 관례이고, 설명을 더하면 줄에 글자가 늘어난다).
  // 2026-11-10에 전용 손잡이가 없어지면서 그 Semantics 라벨(`todoReorderHandle = '순서 바꾸기'`)도
  // 지웠다 — 끌기를 시작하는 자리가 줄 전체이고 라벨을 붙일 요소가 없다. 스크린리더 사용자가
  // 순서를 바꾸는 수단은 `SliverReorderableList`가 줄마다 붙여 주는 "위로/아래로 이동" 시맨틱
  // 액션이고, 그 문구는 Flutter(`WidgetsLocalizations`)의 ko 번역에서 온다.
  // saveTodoFailed와 따로 둔다 — 실패한 것이 "저장"이 아니라 "순서 바꾸기"이고, 한 화면에서
  // 둘이 같은 말을 하면 무엇이 안 됐는지 알 수 없다.
  static const todoReorderFailed = '순서를 바꾸지 못했습니다. 다시 시도해주세요.';

  static const battleCreate = '대결 만들기';
  static const battleTypeSpeed = '속도전';
  static const battleTypeQuality = '품질전';
  static const battleTitleHint = '무엇을 걸고 대결할까요?';
  // 제목 칸 아래 안내(proof-action). 바로 안 보이는 일도 AI가 찍을 장면(증명 행동)으로 바꾸므로 "사진 한 장으로
  // 증명할 수 있어야" 같은 좁은 말을 쓰지 않는다. 속도전·혼자 도전은 같은 문장이다("대결"이 없다).
  static const battleTitleHintSpeed = '사진에 바로 안 보이는 일은 AI가 찍을 장면을 제안해요. 예: 아침 7시 기상, 책상 정리 완료';
  // 품질전은 "아침 7시 기상"을 예로 들지 않는다 — 그 예시로 만들면 우열을 가를 요소가 없어 막히고 1회가 사라진다.
  // 예시는 품질전이 통과하는 제목(spec 예시표)에서 골랐다.
  static const battleTitleHintQuality = '품질전은 누가 더 잘했는지 사진으로 가를 수 있어야 해요. 예: 설거지, 독서';
  static const battleRecruitSubmitted = '모집을 등록했습니다.';

  static const todoTitle = '할 일';
  static const battleFind = '대결 찾기';
  // 찾기 탭이 남의 모집 하나짜리 목록이 되어 섹션 헤더(모집 중인 대결)가 없어졌다.
  static const battleMyRecruits = '내가 등록한 모집';
  static const battleJoined = '매칭되어 대결이 시작됐습니다.';
  static const battleLoadRecruitsFailed = '모집 목록을 불러오지 못했습니다.';
  static const battleRecruitCancel = '모집 취소';
  static const battleRecruitCancelled = '모집을 취소했습니다.';
  static const battleRecruitCancelFailed = '취소에 실패했습니다. 다시 시도해주세요.';
  // 카드의 두 동작이 아이콘만 남으면서(2026-11-12 오너 확정) 글자로 하던 경고가 사라졌다.
  // 오탭 한 번에 모집이 없어지므로 포기와 같은 급으로 한 번 확인받는다.
  static const battleRecruitCancelConfirmTitle = '모집을 취소할까요?';
  static const battleRecruitCancelConfirm =
      '올려 둔 모집이 없어지고 AI가 만든 판정 기준도 함께 사라져요. 다시 올리려면 기준을 새로 만들어야 해요.';

  // 모집 찾기: 검색·필터·무한 스크롤·빈 상태 3종.
  static const battleSearchHint = '제목으로 찾기';
  static const battleFilterAll = '전체';
  static const battleDurationBandQuick = '1시간 안';
  static const battleDurationBandDay = '하루 안';
  static const battleDurationBandMulti = '며칠';
  static const battleFilterClear = '조건 지우기';
  static const battleRecruitsEmptyNone = '아직 올라온 모집이 없어요.';
  static const battleRecruitsEmptyNoneHint = '내가 먼저 걸어 두면 누군가 참가할 수 있어요.';
  static const battleRecruitsEmptyFiltered = '조건에 맞는 모집이 없어요.';
  static const battleRecruitsEmptyFilteredHint = '검색어나 필터를 바꿔 보세요.';
  static const battleRecruitsLoadMoreFailed = '다음 목록을 불러오지 못했어요.';
  static const battleMyRecruitWaiting = '아직 아무도 참가하지 않았어요.';

  static const battleMyBattles = '내 대결';
  // 구역 머리글. 모집 구역의 제목이 박스 안에서 밖으로 나오면서(2026-11-12 오너 확정) 이쪽도
  // 머리글을 갖는다 — 한쪽만 이름이 있으면 나머지가 "그 밖의 것"으로 읽힌다.
  static const battleMyActiveBattles = '내가 참가하고 있는 대결';
  static const battleMyBattlesEmpty = '진행 중인 대결이 없어요.';
  // 로그인 직후 첫 탭이 `내 대결`이고, 아무것도 없는 새 계정이 이 앱이 무엇인지 알 수 있는 유일한 자리다.
  // 온보딩 화면을 따로 만들지 않고 빈 상태 위 블록 한 장으로만 말한다(audit.md M6, 오너 승인 문구).
  static const battleIntroMatching = '같은 할 일을 걸고 둘이 겨뤄요. 먼저 참가한 사람과 자동으로 매칭돼요.';
  static const battleIntroEvidence = '증거는 앱에서 찍은 사진 한 장이에요.';
  static const battleIntroJudging = '서로 판정하고 의견이 갈리면 AI가 기준으로 확정해요.';
  // 모집 1건이 있는 상태의 "진행 중은 아직 없다". 위 빈 상태와 달리 유도 버튼을 달지 않는다.
  static const battleNoActiveBattlesYet = '진행 중인 대결은 아직 없어요.';
  static const battleFinishedInProfile = '지난 대결은 프로필에서 볼 수 있어요.';
  static const battleLoadListFailed = '대결 목록을 불러오지 못했습니다.';
  static const battleLoadDetailFailed = '대결 정보를 불러오지 못했습니다.';
  static const battleStatusPending = '모집 중';
  static const battleStatusActive = '진행중';
  static const battleStatusJudging = '판정중';
  static const battleStatusFinished = '종료';
  static const battleStatusDisputed = '미결';
  static const battleStatusDraw = '무승부';
  static const battleStatusVoided = '무효';

  static const battleDuration = '기간';
  // 기간은 분 단위 커스텀이라 라벨을 고정 상수로 덮을 수 없다. 떨어지는 가장 큰 단위로 말한다.
  static String battleDurationDays(int days) => '$days일';
  static String battleDurationHours(int hours) => '$hours시간';
  static String battleDurationMinutes(int minutes) => '$minutes분';
  static const battleDurationCustom = '직접 입력';
  static const battleDurationQuick = '자주 쓰는 기간';
  static const battleDurationUnitMinute = '분';
  static const battleDurationUnitHour = '시간';
  static const battleDurationUnitDay = '일';
  static const battleDurationHint = '숫자';
  static const battleDurationRequired = '기간을 정해 주세요.';
  static const battleDurationOutOfRange = '1분에서 7일 사이로 정해 주세요.';
  static const battleDurationNotice = '마감은 상대가 매칭되는 순간부터 시작돼요.';
  static const battleDurationShortWarning = '짧은 기간을 고르면 매칭 알림을 놓쳤을 때 손도 못 대고 질 수 있어요.';
  static const battleDurationWindowNotice = '기간은 사진을 내는 시간이고, 마감 뒤 24시간 동안 서로 판정해요.';
  static const battleDeadlinePassed = '마감이 지났어요. 곧 결과가 정리돼요.';
  // 제출 창(기간)과 판정 창(마감 뒤 24시간)은 서로 다른 시계다. 헤더에서 두 줄로 갈라 보여 준다.
  static const battleSubmitDeadlineLabel = '사진 마감';
  static const battleJudgeDeadlineLabel = '판정 마감';
  static const battleDeadlineClosed = '마감됨';
  static const battleJudgeDeadlineClosed = '기한이 지나 자동으로 처리돼요';
  // 속도전 아무도 통과 못함(마감 또는 양쪽 판정 소진), 품질전 제출 없음·둘 다 기준 미달.
  // 마감 전에 끝나는 경우도 있어서 "시간이 다 됐다"로만 말하지 않는다.
  static const battleDrawMessage = '승부를 가를 기준 통과가 없어 무승부로 끝났어요.';
  static String battleDeadlineLeft(String remaining) => '$remaining 남음';

  // 내 대결 목록의 상태 한 줄. 푸시가 없는 MVP에서 "알림 대상 사건"을 앱 안에서 확인하는 자리다.
  static const battleListSettling = '마감됨 · 판정 마무리 중';
  // mutual-judge: judging은 이제 AI가 아니라 참가자 상호 판정 창이다. 두 유형 공통.
  static const battleListJudging = '서로 판정하는 중이에요';
  static const battleListOpponentSubmitted = '상대가 제출했어요';
  // 판정 창 단계별 한 줄. 단계는 judgmentStageOf가 서버 값으로 고르고 여기서 문장만 붙인다.
  // "AI가 다시 보고 있어요"는 상세 화면 문구(battleJudgmentAiTitle)를 그대로 쓴다.
  static const battleListMyJudgeTurn = '내가 판정할 차례예요';
  static const battleListWaitingOpponentJudge = '상대 판정을 기다려요';
  // 제출 창인데 내 사진이 아직 없다. 푸시가 없으니 이 줄이 유일한 독촉이다.
  static const battleListNotSubmitted = '아직 사진을 내지 않았어요';

  static const battleVersus = 'vs';
  static const battleMe = '나';
  static const battleOpponent = '상대';
  static const vsIntroVersus = 'VS';
  // 화면 읽기 사용자에게 인트로를 한 번에 읽어 준다.
  static String vsIntroSemantics(String me, String opponent) => '$me 대 $opponent';
  static const battleYouWon = '승리했습니다!';
  static const battleYouLost = '아쉽지만 패배했어요.';
  // 결과 배너 부제와 점수 변화. 값은 전부 서버가 정해 둔 것을 옮긴다.
  static const battleCompletedLoss = '기준은 통과했지만 상대가 먼저 통과했어요.';
  static const battleWonByOpponentNoShow = '상대가 제출하지 않아 승리했어요.';
  static const battleVerdictReasonLabel = 'AI 판정 사유';
  static const battleScoreChangeLabel = '점수 변화';
  static String battleScoreDelta(int delta) => delta > 0 ? '+$delta점' : '$delta점';
  static const battleScoreFloorNote = '점수는 0점 아래로 내려가지 않아요.';

  static const battleEvidencePhotoLoadFailed = '사진을 불러오지 못했어요.';

  // 증거 사진 제출. 증거는 앱 카메라로 찍은 사진만이다(갤러리 경로 없음).
  // mutual-judge: 제출 즉시 AI가 판정하지 않는다. 판정은 마감(또는 양쪽 제출) 뒤 상호 판정 창에서
  // 일어나고, 그 화면은 4단계에서 만든다 — 여기서는 제출·교체만 다룬다.
  static const battleEvidenceSectionTitle = '내 증거';
  static const battleEvidenceTakePhoto = '사진 찍기';
  static const battleEvidenceRetake = '다시 찍기';
  static const battleEvidenceSubmit = '제출';
  static const battleEvidenceUploading = '사진을 올리고 있어요';
  static const battleEvidenceSubmitting = '제출하고 있어요';
  static const battleEvidenceHistoryTitle = '내 제출 이력';
  // 종결 뒤에는 양쪽 제출이 사진·사유와 함께 열린다(진행 중에는 서버가 상대 행을 주지 않는다).
  static const battleEvidenceNoSubmission = '제출한 사진이 없어요.';
  static const battleEvidenceCaptureFailed = '사진을 찍지 못했어요. 다시 시도해주세요.';
  static const battleEvidenceSubmitFailed = '제출에 실패했습니다. 다시 시도해주세요.';
  // 속도전: 상대가 아직 내지 않은 동안에만 교체할 수 있다. 교체하면 제출 시각이 다시 찍힌다.
  static const battleEvidenceSubmittedWaitingOpponent =
      '제출했어요. 상대가 제출하기 전까지 사진을 바꿀 수 있어요.';
  static const battleEvidenceReplace = '사진 바꾸기';
  static const battleEvidenceReplaceHint =
      '상대가 제출하기 전까지 바꿀 수 있어요. 바꾸면 제출 시각이 다시 기록돼요.';
  // 서버가 촬영 시각과 수신 시각을 대조해 10분 넘게 벌어진 사진을 거부한다(도메인 규칙).
  // 그 사실을 업로드를 다 마친 뒤가 아니라 미리보기에서 미리 말한다. 카운트다운은 두지 않는다.
  // 속도전·품질전 두 미리보기가 같이 쓴다.
  static const battleEvidenceCaptureWindow = '찍은 지 10분 안에 제출해야 해요.';
  // 상대 영역. 진행 중에는 사진도 제출 시각도 보여 주지 않는다(서버도 내주지 않는다) — "제출했다"는
  // 사실 하나만 보인다.
  static const battleEvidenceOpponentTitle = '상대 제출';
  static const battleEvidenceOpponentWaiting = '아직 제출 전';
  static const battleEvidenceOpponentSubmitted = '제출했어요';

  // 품질전 제출. 한 번만 낼 수 있고 재제출 수단이 없어서 제출 전에 반드시 확인받는다(결정 14).
  static const battleEvidenceQualityOnce = '품질전은 한 번만 낼 수 있어요. 기간 안에 더 완벽하게 해낸 사람이 이겨요.';
  static const battleEvidenceQualitySubmit = '제출 (한 번만 가능)';
  static const battleEvidenceQualityConfirmTitle = '이 사진으로 제출할까요?';
  static const battleEvidenceQualityConfirm = '품질전은 한 번만 낼 수 있어요. 제출한 뒤에는 다시 찍을 수 없어요.';
  static const battleEvidenceQualitySubmittedTitle = '제출 완료';
  static const battleEvidenceQualityWaiting = '상대가 제출하면 판정이 시작돼요.';
  static const battleVoidedMessage = 'AI 판정이 계속 실패해 무효가 됐어요. 점수·전적에 반영되지 않아요.';

  // 상호 판정 창(judging). 속도전·품질전 공통. 묻는 것은 정해진 선택지뿐이고 자유 텍스트는 없다.
  // 승패는 서버가 정한다 — 이 화면은 내 답만 보낸다.
  static const battleJudgmentSectionTitle = '판정';
  static const battleJudgmentOnce = '판정은 한 번만 할 수 있어요. 보낸 뒤에는 바꿀 수 없어요.';
  static const battleJudgmentMinQuestion = '상대 사진이 최소 기준을 통과했나요?';
  static const battleJudgmentPassed = '통과했어요';
  static const battleJudgmentFailed = '통과하지 못했어요';
  static const battleJudgmentRejectHint = '통과하지 못했다고 하면 AI가 다시 봐요.';
  static const battleJudgmentSuperiorityQuestion = '우열 기준으로 볼 때 누가 더 잘했나요?';
  static const battleJudgmentSuperiorMe = '내가 더 잘했어요';
  static const battleJudgmentSuperiorOpponent = '상대가 더 잘했어요';
  static const battleJudgmentSend = '판정 보내기';
  static const battleJudgmentSending = '판정을 보내고 있어요';
  static const battleJudgmentConfirmTitle = '이 판정을 보낼까요?';
  static const battleJudgmentConfirm = '보낸 뒤에는 바꿀 수 없어요. 결과는 서버가 정해요.';
  static const battleJudgmentSent = '판정을 보냈습니다.';
  static const battleJudgmentSendFailed = '판정을 보내지 못했습니다. 다시 시도해주세요.';
  static const battleJudgmentPhotoUnavailable = '상대 사진을 불러오지 못해 지금은 판정할 수 없어요.';
  // 판정 단계별 안내. 전부 서버가 기록한 값(status·has_submitted·has_judged·판정 기한)에서 고른다.
  static const battleJudgmentSentTitle = '판정을 보냈어요';
  static const battleJudgmentWaitingOpponent = '상대가 판정하면 결과가 나와요.';
  static const battleJudgmentNothingTitle = '판정할 것이 없어요';
  static const battleJudgmentNothing = '상대가 사진을 내지 않아 판정할 증거가 없어요. 상대 판정을 기다리고 있어요.';
  static const battleJudgmentAiTitle = 'AI가 다시 보고 있어요';
  static const battleJudgmentAi = '판정이 갈려서 AI가 확정된 기준으로 다시 판정해요. 결과가 나오면 여기에 보여요.';
  static const battleJudgmentWindowClosedTitle = '판정 기한이 지났어요';
  static const battleJudgmentWindowClosed = '판정하지 않으면 상대를 인정한 것으로 처리돼요. 곧 결과가 정리돼요.';
  // 판정 진행 줄(보낸 뒤·대기 — design-judging-buttons 1C, 오너 결정 4). 상대 줄은 "보냈는가"만 말한다.
  static const battleJudgmentProgressMine = '내 판정';
  static const battleJudgmentProgressOpponent = '상대 판정';
  static const battleJudgmentProgressAi = 'AI 재판정';
  static const battleJudgmentProgressSent = '보냈어요';
  static const battleJudgmentProgressWaiting = '기다리는 중';
  static const battleJudgmentProgressReviewing = '보고 있어요';
  static const battleJudgmentProgressNoPhoto = '판정할 사진 없음';
  static const battleJudgmentProgressMissed = '기한 지남';

  static const battleForfeit = '대결 포기';
  static const battleForfeitConfirmTitle = '대결을 포기할까요?';
  // 속도전·품질전 모두 포기한 쪽이 지고 상대가 이긴다.
  static const battleForfeitConfirm = '포기하면 패배로 끝나고 3점이 깎여요. 상대가 승리해요.';
  static const battleForfeitDone = '대결을 포기했습니다.';
  static const battleForfeitFailed = '포기에 실패했습니다. 다시 시도해주세요.';

  // 혼자 도전(bot-redefine, 2026-12-01). 상대가 없다 — "대결"·"연습"·"봇"이라는 말을 쓰지 않고,
  // 결과는 승/패가 아니라 "지킴/못 지킴"으로 말한다. 연속 지킴은 "N번"이고 "N일"이라 부르지 않는다
  // (도전하지 않은 날이 기록을 끊지 않으므로 날짜로 읽히면 사실과 다르다 — spec R10).
  // "5분"이 들어가는 문장은 숫자를 서버 값(get_solo_setup)에서 받아 끼운다(앱이 5를 들고 있지 않다).
  static const soloEntryTitle = '혼자 도전';
  static String soloEntryHint(int windowMinutes) =>
      '할 일 하나를 걸고 $windowMinutes분 안에 시작해요. 마감은 내가 정하고, 끝은 AI가 확인해요.';
  static const soloTag = '혼자 도전';
  static String soloDailyLeft(int left, int limit) => '오늘 $left번 남았어요 (하루 $limit번)';
  static String soloDailyNone(int limit) => '오늘 혼자 도전 $limit번을 다 썼어요. 자정이 지나면 다시 걸 수 있어요.';
  static const soloStartTitle = '혼자 도전 걸기';
  static const soloTitleLabel = '무엇을 할까요?';
  static const soloTitleHint = '예: 설거지, 빨래 개기';
  static const soloTitleRequired = '무엇을 할지 써 주세요.';
  static const soloDeadlineLabel = '마감';
  static const soloDeadlineHint = '시작을 누른 순간부터 흘러요';
  static const soloConsentNeeded = 'AI가 마무리 사진을 확인하는 기능이라 동의가 필요해요.';
  static const soloMakeCriteria = 'AI 기준 만들기';
  static const soloStartWithCriteria = '이 기준으로 시작';
  static String soloStartRuleWindow(int windowMinutes) =>
      '시작하면 $windowMinutes분 안에 시작 사진을 내야 해요. 못 내면 바로 못 지킴이에요.';
  static String soloStartRuleScore(int limit) =>
      '지키면 +1점, 못 지키면 -1점이에요(사람과의 대결은 +3점). 하루 $limit번까지 걸 수 있어요.';
  static const soloStartRuleMove = '할 곳이 멀면 출발하는 모습을 찍어도 돼요.';
  static const soloReplayCriteriaNote = '기준을 바꾸려면 새로 걸어 주세요.';
  static const soloStartNow = '지금 시작하기';
  static String soloStartWindowCountdown(String time) => '시작 사진까지 $time';
  static String soloStartAndFinishCountdown(String time) => '시작·마무리 모두 $time 안에';
  static const soloStartPhotoGuide =
      '시작했다는 사진을 찍어 주세요. 무엇을 찍든 괜찮아요(내용은 판정하지 않아요). '
      '갈 곳이 멀면 운동화를 신은 발처럼 시작하는 모습을 찍으세요.';
  static const soloShootStart = '시작 사진 찍기';
  static const soloShootFinish = '마무리 사진 내기';
  static const soloShootFinishNow = '바로 마무리 사진 내기';
  static const soloShootAgain = '다시 찍기';
  static const soloFinishNowHint = '금방 끝나는 일이면 마무리 사진 하나로 시작도 증명돼요.';
  static String soloStartProvedAt(String time) => '시작 확인됨 · $time';
  static const soloStartProvedByFinish = '마무리 사진으로 시작이 확인됐어요.';
  static const soloStartSubmitting = '시작 사진을 보내고 있어요.';
  static const soloFinishJudging = 'AI가 마무리 사진을 보고 있어요. 최대 40초쯤 걸려요.';
  static const soloJudging = 'AI가 마무리 사진을 보고 있어요.';
  static String soloJudgingDelayed(int graceMinutes) =>
      '판정이 늦어지고 있어요. 결과가 나오면 여기에 보여요(알림도 가요). '
      '판정이 늦어 마감이 빠듯해지면 마지막 사진을 낼 시간을 $graceMinutes분 더 드려요.';
  static const soloRetryTitle = '기준을 통과하지 못했어요.';
  static const soloRetryBody = '마감 전에 한 번 더 낼 수 있어요. 이번이 마지막이에요.';
  static String soloRetryGraceBody(int graceMinutes) =>
      '판정이 늦어져 마지막 사진을 낼 시간을 $graceMinutes분 더 드려요.';
  static String soloRetryGraceCountdown(String time) => '마지막 사진까지 $time';
  static const soloSettling = '결과를 정리하고 있어요.';
  static const soloResultKept = '지켰어요';
  static const soloResultMissed = '못 지켰어요';
  static const soloResultVoided = '무효예요';
  static const soloResultCancelled = '취소됐어요';
  static const soloReasonKept = '마감 안에 AI 확인을 통과했어요.';
  static String soloReasonNotStarted(int windowMinutes) => '$windowMinutes분 안에 시작 사진을 내지 않았어요.';
  static const soloReasonBelowCriteria = '마무리 사진이 기준을 통과하지 못했어요.';
  static const soloReasonDeadlinePassed = '마감까지 마무리 사진을 내지 않았어요.';
  static const soloReasonForfeit = '포기했어요.';
  static const soloReasonVoided = 'AI 판정이 끝내 실패했어요. 점수는 그대로이고 오늘 횟수는 돌아왔어요.';
  static const soloLabelKept = '지킴';
  static const soloLabelMissed = '못 지킴';
  static const soloLabelVoided = '무효';
  static String soloStreakChip(int n) => '연속 지킴 $n번';
  static String soloStreakAtRisk(int n) => '지금 연속 지킴 $n번 · 못 지키면 0으로 돌아가요';
  static const soloStreakFirst = '지키면 연속 지킴 1번이 돼요';
  static String soloStreakAfterKept(int n) => '연속 지킴 $n번이 됐어요';
  static const soloStreakReset = '연속 지킴이 0으로 돌아갔어요';
  static const soloStreakUnchanged = '연속 지킴은 그대로예요';
  static const soloStartPhotoLabel = '시작 사진';
  static const soloFinishPhotoLabel = '마무리 사진';
  static const soloJudgedByAi = 'AI가 판정했어요';
  static const soloReplay = '다시 걸기';
  static const soloForfeitConfirmTitle = '혼자 도전을 포기할까요?';
  static String soloForfeitConfirm(int streak) => streak > 0
      ? '포기하면 못 지킴으로 끝나요. 1점이 깎이고 연속 지킴 $streak번이 0이 돼요.'
      : '포기하면 못 지킴으로 끝나요. 1점이 깎여요.';
  static const soloAlreadySettled = '이미 결과가 정해져 포기할 수 없어요. 곧 결과가 보여요.';
  static const soloErrorDailyLimit = '오늘 혼자 도전 횟수를 다 썼어요.';
  static const soloErrorReplayInvalid = '이 기록은 다시 걸 수 없어요.';
  static const soloErrorStartWindowClosed = '시간이 지나 시작 사진을 받을 수 없어요.';
  static const soloErrorJudging = 'AI가 앞 사진을 보고 있어요. 결과가 나온 뒤에 다시 낼 수 있어요.';
  static const soloErrorNoAttempts = '마무리 사진은 두 번까지 낼 수 있어요.';
  static const soloErrorGracePassed = '더 드린 시간이 지나 사진을 받을 수 없어요.';
  static const soloLoadSetupFailed = '혼자 도전을 준비하지 못했어요.';
  static const soloStartFailed = '혼자 도전을 시작하지 못했어요. 다시 시도해주세요.';
  static const soloLoadFailed = '혼자 도전을 불러오지 못했어요.';
  static String soloDeadlineIn(String left) => '마감까지 $left';
  static String soloDeadlineAt(String at, String left) => '$at까지 · $left 남음';
  // 긴 마감의 날짜·시각('12월 3일 (목) 오후 3:00'). 알림 시각(notificationTime)과 같은 꼴에 요일만 더했다.
  // [weekday]는 DateTime.weekday(월=1 … 일=7)다.
  static const soloWeekdays = ['월', '화', '수', '목', '금', '토', '일'];
  static String soloDeadlineDate({
    required int month,
    required int day,
    required int weekday,
    required bool isAm,
    required int hour12,
    required int minute,
  }) =>
      '$month월 $day일 (${soloWeekdays[weekday - 1]}) ${isAm ? '오전' : '오후'} $hour12:${minute.toString().padLeft(2, '0')}';
  static const soloPhaseJudging = 'AI 확인 중';
  static const soloPhaseRetry = '한 번 더 낼 수 있어요';
  static const battleLostByForfeit = '내가 기권해서 졌어요.';
  static const battleWonByForfeit = '상대가 기권해서 이겼어요.';

  // AI 데이터 제공 동의(제3자 제공·국외 이전). 항목 문구는 decisions.md 48·69번 기준.
  static const aiConsentTitle = 'AI 데이터 제공 동의';
  // 동의 고지 — bot-redefine 확정 문안(2026-12-01 오너 승인, docs/specs/bot-redefine/design.md §8.1).
  // 아래 네 문장(intro·items·refusal·required·withdrawAfter)은 **같은 사실을 말해야 하고**, 앱 밖
  // `privacy.html`(별도 저장소 `todododo-legal`)도 **같은 시행일로** 함께 맞춘다(오너 몫). 법적 고지라
  // 문구를 바꾸려면 오너 승인이 필요하다. 제공 항목의 종류(제목·기준·사진)와 받는 자는 그대로다 —
  // 혼자 도전의 시작 사진은 Google로 보내지 않는다.
  static const aiConsentIntro =
      '대결 결과는 먼저 참가자끼리 판정하고, 결론이 나지 않으면 AI가 판정해요. 혼자 도전의 마무리 사진은 '
      'AI가 바로 확인해요. 이를 위해 아래 정보를 해외 AI 사업자에게 제공해요.';
  static const aiConsentDetailsTitle = '제공 내용';
  static const aiConsentRecipientLabel = '받는 자';
  static const aiConsentRecipient = 'Google LLC (미국)';
  static const aiConsentItemsLabel = '제공 항목';
  static const aiConsentItems =
      '대결·혼자 도전의 제목, 판정 기준(품질전은 우열 기준 포함), 증거 사진(혼자 도전의 시작 사진은 보내지 않아요)';
  static const aiConsentPurposeLabel = '이용 목적';
  static const aiConsentPurpose = 'AI 판정. Google이 자사 서비스 개선에 쓰거나 사람이 검토할 수 있어요.';
  static const aiConsentRetentionLabel = '보유 기간';
  static const aiConsentRetention = 'Google 정책에 따름';
  static const aiConsentRefusalLabel = '거부할 권리';
  static const aiConsentRefusal =
      '동의하지 않을 수 있어요. 동의하지 않으면 AI를 쓰는 기능(사람과의 대결, 혼자 도전)을 쓸 수 없고, '
      '개인 할 일 기능은 그대로 쓸 수 있어요.';
  static const aiConsentPrivacyPolicy = '개인정보처리방침';
  static const aiConsentAgree = '동의하고 계속';
  static const aiConsentDisagree = '동의하지 않음';
  static const aiConsentRequired = 'AI 판정을 쓰는 기능이라 동의가 필요해요. 개인 할 일은 동의 없이 쓸 수 있어요.';
  static const aiConsentGiveFailed = '동의를 저장하지 못했습니다. 다시 시도해주세요.';
  static const aiConsentLoadFailed = '동의 상태를 불러오지 못했습니다.';
  static const aiConsentSection = 'AI 데이터 제공 동의';
  static String aiConsentStatusGiven(String date) => '동의함 ($date)';
  static const aiConsentStatusNotGiven = '동의 안 함';
  static const aiConsentGive = '동의하기';
  static const aiConsentWithdraw = '동의 철회';
  static const aiConsentWithdrawConfirmTitle = '동의를 철회할까요?';
  // 철회 확인 줄(design §5.11). 0인 줄은 그리지 않는다 — aiConsentWithdrawLines가 고른다.
  static String aiConsentWithdrawBattles(int n) => '진행 중인 사람과의 대결 $n개는 포기(패배, -3점) 처리돼요.';
  static String aiConsentWithdrawSolos(int n) => '진행 중인 혼자 도전 $n개는 못 지킴(각 -1점)으로 끝나요.';
  static String aiConsentWithdrawStreak(int n) => '연속 지킴 $n번이 0으로 돌아가요.';
  static String aiConsentWithdrawPending(int n) => '모집 중인 대결 $n개는 취소돼요.';
  static String aiConsentWithdrawTargets(String titles, int more) =>
      more > 0 ? '끝나는 것: $titles …(+$more개)' : '끝나는 것: $titles';
  static const aiConsentWithdrawAfter = '다시 동의하기 전까지 사람과의 대결과 혼자 도전을 할 수 없어요. 지난 기록은 그대로 남아요.';
  static const aiConsentWithdrawImpactFailed = '진행 중인 대결을 확인하지 못했어요. 잠시 후 다시 시도해주세요.';
  static const aiConsentWithdrawConfirm = '철회하기';
  static const aiConsentWithdrawDone = '동의를 철회했습니다.';
  static const aiConsentWithdrawFailed = '동의 철회에 실패했습니다. 다시 시도해주세요.';

  // AI 판정 기준(생성·수정·차단).
  static const battleCriteriaGenerate = 'AI 기준 만들기';
  // 캐시 적중(criteria-cache)에서는 "지금 만들고 있다"는 시제가 어긋난다. 두 경우에 모두 참인 문구다
  // (만든 주체가 AI라는 사실은 적중에서도 어긋나지 않으므로 'AI 판정 기준'은 남긴다).
  static const battleCriteriaGenerating = 'AI 판정 기준을 준비하고 있어요';
  // 40초는 **미적중 최악**을 덮는 숫자다(캐시 조회 임베딩 5초 + AI 생성 30초가 앞뒤로 쌓인다).
  // 적중은 거의 즉시 끝나지만 "최대"라서 그때도 거짓이 아니다(criteria-cache).
  static const battleCriteriaGeneratingDetail = '최대 40초 정도 걸려요';
  static const battleCriteriaMinTitle = '최소 기준';
  // 기준 확정·참가 전(모집 상세)·상호 판정 세 자리가 이 한 줄을 함께 쓴다(proof-action). "시각은 기준이
  // 아니다"가 "무엇을 찍으면 통과인가"와 같은 자리에서 읽혀야 제목의 시각으로 불복하는 일이 준다.
  static const battleCriteriaMinHint = '이걸 모두 만족하면 통과예요. 기준은 사진에 보일 장면만 적어요 — 시각과 시간은 마감이 지켜요.';
  static const battleCriteriaSuperiorityTitle = '우열 기준';
  static const battleCriteriaSuperiorityHint = '둘 다 통과하면 이걸로 승자를 가려요';
  static const battleCriteriaEdit = '수정';
  static const battleCriteriaSubmit = '이 기준으로 올리기';
  static const battleCriteriaRecheck = '다시 검사하기(1회 차감)';
  // 기준이 마음에 들지 않을 때 AI에게 새로 묻는 길. **적중 여부와 무관하게 늘 있다**(버튼의
  // 존재로 적중이 누설되지 않고, AI가 방금 만든 기준도 마음에 안 들 수 있다).
  static const battleCriteriaRegenerate = '기준 다시 만들기(1회 차감)';
  // 차단 화면의 탈출구. 캐시된 차단이 사용자를 영구히 막는 경로가 없어야 한다(spec P0).
  static const battleCriteriaRecheckBlocked = 'AI에게 다시 확인받기(1회 차감)';
  static const battleCriteriaRevert = '원래 기준으로 되돌리기';
  // 기준 생성 차단의 두 갈래(proof-action). 본문은 AI의 한 줄 사유(캐시 적중이면 서버의 고정 문장)다.
  static const battleCriteriaBlockedNoScene = '찍을 장면을 찾지 못해 대결로 만들 수 없어요';
  static const battleCriteriaBlockedQualityOnly = '누가 더 잘했는지 사진으로 가를 수 없어 품질전으로는 만들 수 없어요';
  // AI가 빠뜨려도, 캐시 고정 문장이어도 늘 보이게 앱이 붙인다.
  static const battleCriteriaBlockedQualityOnlyAlt = '같은 제목을 속도전이나 혼자 도전으로는 걸 수 있어요.';
  static const battleCriteriaFixTitle = '제목 고치기';
  // 품질전만 막혔을 때는 유형을 바꾸는 것도 탈출구다(입력 단계로 돌아간다 — 유형을 자동으로 바꾸지 않는다).
  static const battleCriteriaFixTypeOrTitle = '유형이나 제목 고치기';
  // 혼자 도전 쪽 차단. "대결"이라는 말을 쓰지 않는다.
  static const soloCriteriaBlocked = '찍을 장면을 찾지 못해 혼자 도전으로 걸 수 없어요';
  // 사용자가 고친 기준을 재검사가 막았을 때(대결 만들기·혼자 도전·모집 기준 수정 공통).
  static const criteriaEditBlocked = '고친 기준으로는 쓸 수 없어요';
  static const battleCriteriaAdd = '기준 추가';
  static const battleCriteriaRemove = '기준 삭제';
  static String battleCriteriaCallsLeft(int left) => '오늘 남은 기준 생성 $left/10회';
  // 한도 소진 **안내**(차단이 아니다). 버튼을 막지 않으므로 "내일 다시"라고 조언하지 않고,
  // "그래도 받을 수 있어요" 같은 설명도 붙이지 않는다(캐시의 존재를 알리는 것이 된다).
  static const battleCriteriaCallsExhausted = '오늘 기준 만들기 횟수를 다 썼어요.';
  static const battleCriteriaTooFew = '기준은 최소 1개가 필요해요.';
  static const battleCriteriaTooMany = '기준은 최대 5개까지예요.';
  static const battleCriteriaItemEmpty = '비어 있는 기준이 있어요.';
  static const battleCriteriaItemTooLong = '기준 하나는 100자까지 쓸 수 있어요.';
  // 기준을 만드는 중이거나 만든 기준을 들고 있을 때 화면을 떠나려 하면 한 번 확인한다.
  // 입력만 해 둔 상태에서는 묻지 않는다(잃는 것이 없다).
  static const battleCriteriaLeaveTitle = '기준 만들기를 그만둘까요?';
  // 제목은 화면이 넘긴다 — 수정 화면에서는 만들던 중이 아니라 고치던 중이다. 본문은 양쪽 모두 맞다.
  static const battleCriteriaLeaveEditTitle = '기준 수정을 그만둘까요?';
  // 캐시 적중에서는 "사용한 횟수"가 없다(거짓이 된다). 두 경우에 모두 참인 문구로 바꿨다 -
  // 나가면 손해가 있다는 무게는 남기면서 한도를 쓴다고 주장하지 않는다(criteria-cache design 5.4).
  static const battleCriteriaLeaveBody = '지금 나가면 받은 기준이 사라져요. 다시 받으려면 처음부터 다시 해야 해요.';
  static const battleCriteriaEditRecruit = '기준 수정';
  static const battleCriteriaApply = '기준 바꾸기';
  static const battleCriteriaApplied = '기준을 바꿨습니다.';

  // 모집 상세 시트와 전적 카드.
  static const battleRecruitJoinWithCriteria = '이 기준으로 참가';
  static const battleTypeSpeedTagline = '기준을 먼저 통과한 사람이 이겨요';
  static const battleTypeQualityTagline = '기간 안에 더 완벽하게 해낸 사람이 이겨요';
  static const battleRecruitCreatorLabel = '만든 사람';
  static const battleCriteriaChanged = '생성자가 기준을 바꿨어요. 바뀐 기준을 확인한 뒤 참가해 주세요.';
  static String playerScoreLabel(int score) => '$score점';
  static String playerRecordLabel(int wins, int losses, int draws) => '$wins승 $losses패 $draws무';
  static const playerStatsUnknown = '전적 없음';

  // 서버 오류 코드별 문구. 서버 메시지를 그대로 보여 주지 않는다.
  static const battleErrorAlreadyMatched = '이미 다른 사람이 참가했어요.';
  static const battleErrorCriteriaCallLimit = '오늘 기준 만들기 횟수를 다 썼어요. 내일 다시 시도해주세요.';
  static const battleErrorCheckInvalid = '기준 확인이 만료됐어요. 기준을 다시 만들어 주세요.';
  static const battleErrorNotPending = '이미 매칭되어 기준을 바꿀 수 없어요.';
  static const battleErrorAiFailed = 'AI가 응답하지 않았어요. 잠시 후 다시 시도해 주세요.\n'
      '(횟수는 차감되지 않았어요)';
  static const battleErrorCapturedBeforeStart = '대결이 시작되기 전에 찍은 사진은 낼 수 없어요.';
  static const battleErrorCaptureTimeMismatch = '찍은 지 10분이 지난 사진이에요. 다시 찍어 주세요.';
  static const battleErrorDeadlinePassed = '마감이 지나 제출할 수 없어요.';
  // mutual-judge: 상대가 이미 제출해 교체 불가 / 품질전 이미 제출 / 판정 창 열림, 세 경우를 함께 가리킨다.
  static const battleErrorSubmissionLocked = '상대가 이미 제출해서 바꿀 수 없어요.';
  // 상호 판정(submit_judgment)의 거부 코드. 전부 "지금 왜 안 되는지"로 말한다.
  static const battleErrorJudgingNotOpen = '아직 판정할 수 있는 때가 아니에요.';
  static const battleErrorJudgeWindowClosed = '판정 기한이 지나 자동으로 처리됐어요.';
  static const battleErrorAlreadyJudged = '이미 판정했어요. 판정은 한 번만 할 수 있어요.';
  static const battleErrorNothingToJudge = '상대가 사진을 내지 않아 판정할 증거가 없어요.';
  static const battleErrorSuperiorityRequired = '누가 더 잘했는지도 골라 주세요.';
  static const battleErrorUnknown = '요청을 처리하지 못했습니다. 다시 시도해주세요.';

  static const profileTitle = '프로필';
  static const profileLoadFailed = '프로필을 불러오지 못했습니다.';
  static const profileRecordEmpty = '아직 완료된 대결이 없어요.';
  static const profileLoadRecordFailed = '전적을 불러오지 못했습니다.';
  static const profileRecordSection = '전적';
  static const profileLoadStatsFailed = '점수를 불러오지 못했습니다.';
  // 무효는 점수에도 승/패/무에도 들어가지 않는다. 목록에만 남아 숫자와 어긋나 보이므로 이유를 적는다.
  static const profileVoidedExcluded = '무효 대결은 점수와 승/패/무에 넣지 않아요.';
  static const profileHistorySection = '지난 대결';

  // 별명(nickname). 다른 사용자에게 보이는 이름은 별명 하나다 — 실명·이메일은 어디에도 보이지 않는다.
  // 규칙 위반 문구는 서버 오류 코드(NICKNAME_*)에 1:1로 붙는다. 규칙 자체는 서버(check_nickname)에 있다.
  static const nicknameSetupTitle = '별명 정하기';
  static const nicknameSetupIntro =
      '대결 상대와 모집 목록에는 이 별명만 보여요. 실명과 이메일은 다른 사용자에게 보이지 않아요.';
  static const nicknameResetNoticeTitle = '이름이 별명으로 바뀌었어요';
  // "원래 이름은 보관하지 않았다"를 따로 말하지 않는다 — 사용자가 할 수 있는 일(지금 고치기)만 말한다.
  // 예전 이름을 다시 쓰고 싶은 사람은 칸에 직접 적으면 된다(spec P0-3이 허용).
  static const nicknameResetNoticeBody =
      '실명이나 이메일 주소가 다른 사용자에게 보이지 않도록 모든 사용자의 이름을 무작위 별명으로 바꿨어요. '
      '마음에 들지 않으면 지금 고칠 수 있어요.';
  static const nicknameFieldLabel = '별명';
  static const nicknameConfirm = '이 별명으로 시작하기';
  static const nicknameEditTitle = '별명 바꾸기';
  static const nicknameEditTooltip = '별명 바꾸기';
  static const nicknameEditIntro = '바꾸면 모집 목록, 대결 상대의 화면, 지난 대결 기록에 새 별명이 보여요.';
  static const nicknameChanged = '별명을 바꿨어요.';
  static const nicknameSaveFailed = '별명을 저장하지 못했어요. 다시 시도해 주세요.';
  static const nicknameErrorLength = '별명은 2~10자로 정해 주세요.';
  static const nicknameErrorChars = '한글, 영문, 숫자와 띄어쓰기만 쓸 수 있어요.';
  // 끝에 `: $term`을 붙여 조사(이/가) 문제를 피한다. 예약어는 무해한 말이라 걸린 말까지 보여 준다
  // (금칙어는 보여 주지 않는다 — design 2.6).
  static String nicknameErrorReserved(String term) => '앱이나 운영자가 쓰는 말이라 별명에 넣을 수 없어요: $term';
  static const nicknameErrorReservedGeneric = '앱이나 운영자가 쓰는 말이라 별명에 넣을 수 없어요.';
  static const nicknameErrorBanned = '쓸 수 없는 말이 들어 있어요.';
  // 관문에서는 로그아웃이 유일한 출구라 실패를 받는다(프로필의 로그아웃은 실패를 받지 않는다).
  static const logoutFailed = '로그아웃하지 못했어요. 다시 시도해 주세요.';
  // P1-1·P1-2
  static const nicknameSuggestAnother = '다른 별명 추천받기';
  static const nicknameSuggestFailed = '새 별명을 받지 못했어요. 다시 시도해 주세요.';
  static const nicknameRuleHint = '한글·영문·숫자 2~10자, 띄어쓰기는 한 칸씩';
  static String nicknameLength(int length) => '$length/10';

  static const battleRecordWin = '승';
  static const battleRecordLose = '패';
  static const battleRecordDraw = '무';
  // AI 판정 실패로 끝난 대결. 내 기록에만 보이고 승/패/무 집계에 들어가지 않는다.
  static const battleRecordVoided = '무효';

  // 알림 안내. 꺼져 있을 때만 보인다 — 앱 안 on/off 스위치는 두지 않는다(design 결정 4).
  //
  // **문구의 출처가 두 자리로 갈린다**(notification-inbox design 4장):
  // - 푸시(잠금화면) 제목·본문은 서버 `supabase/functions/_shared/notification_text.ts`가 만든다.
  //   앱이 종료된 상태에서도 안드로이드 시스템이 앱 코드 없이 그려야 하기 때문이다.
  // - **앱 안 알림함 줄**은 여기 + `lib/features/notification/domain/notification_line.dart`다.
  //   앱이 떠 있을 때 앱이 그리므로 위 예외를 적용할 근거가 없다.
  // 두 자리는 같은 kind를 **같은 사실**로 읽어야 하고, kind를 늘리면 함께 고친다.
  static const notificationSection = '알림';
  static const notificationDisabled = '알림이 꺼져 있어요';
  static const notificationDisabledGuide = '기기 설정 > 앱 > 투두두두 > 알림에서 켤 수 있어요.';

  // 앱 안 알림함(notification-inbox). 네 탭 앱바의 종 아이콘으로 들어간다.
  static const notificationInboxTitle = '알림';
  // 배지는 점 하나라 색만으로는 전달되지 않는다. 화면 읽기에 이 라벨을 함께 준다.
  static const notificationNewSemantics = '새 알림 있음';
  // 대결을 재촉하지 않는다(spec).
  static const notificationInboxEmpty = '아직 받은 알림이 없어요.';
  static const notificationInboxLoadFailed = '알림을 불러오지 못했어요.';
  // 알림 줄을 눌렀지만 그 대결을 더 볼 수 없을 때. 오류 화면을 띄우지 않고 알림함에 머문다.
  static const notificationBattleGone = '더 볼 수 없는 대결이에요.';
  // payload에 대결 제목이 없거나 빈 문자열일 때. 서버 문구의 '「대결」'과 같은 대체값이다.
  static const notificationFallbackTitle = '대결';
  // 0점은 하한(0점 아래로 내려가지 않는다)에 걸린 경우다. '0점'이라고 적으면 사실과 어긋난다.
  static const notificationScoreUnchanged = '점수 변화 없음';
  // 사건 문구 7종. **지금 기준으로 계산되는 값(남은 시간)과 촉구 문장을 말하지 않는다** —
  // 알림함은 과거 사건의 기록이고 현재 상태의 정답은 대결 상세다(design 원칙 4).
  static const notificationMatched = '상대가 참가했어요';
  static const notificationSubmitted = '상대가 사진을 냈어요';
  static const notificationJudgeTurn = '판정할 차례가 됐어요';
  static const notificationDeadlineSoon = '마감이 다가왔어요';
  static const notificationFinishedWin = '이겼어요';
  static const notificationFinishedLoss = '졌어요';
  static const notificationFinishedDraw = '무승부예요';
  // 혼자 도전 종결(같은 kind 'finished', payload is_solo). 서버 푸시 문구와 같은 사실로 읽는다.
  static const notificationSoloKept = '지켰어요';
  static const notificationSoloMissed = '못 지켰어요';
  static const notificationVoided = '판정이 무효가 됐어요';
  static const notificationCancelled = '상대가 탈퇴해서 취소됐어요';
  // 사건이 일어난 시각. 한 가지 꼴만 쓴다('11월 8일 오후 3:04'). 오늘 것도 같은 꼴이고
  // 상대 표기('3분 전')를 쓰지 않는다. 연도는 적지 않는다(design 4장 "시각 표기").
  static String notificationTime({
    required int month,
    required int day,
    required bool isAm,
    required int hour12,
    required int minute,
  }) =>
      '$month월 $day일 ${isAm ? '오전' : '오후'} $hour12:${minute.toString().padLeft(2, '0')}';

  static const accountSection = '계정';
  static const openSourceLicenses = '오픈소스 라이선스';
  static const accountDelete = '계정 삭제';
  static const accountDeleteConfirmTitle = '정말 계정을 삭제할까요?';
  static const accountDeleteConfirmMessage = '할 일, 증거 사진, 별명이 모두 삭제되고 되돌릴 수 없어요.\n'
      '진행 중인 대결은 승자 없이 취소되고, 이미 끝난 대결 기록에는 "탈퇴한 사용자"로 남습니다.';
  static const accountDeleteConfirm = '삭제하기';
  static const accountDeleteDone = '계정을 삭제했습니다.';
  static const accountDeleteFailed = '계정 삭제에 실패했습니다. 다시 시도해주세요.';

  // 홈 화면 위젯
  //
  // 위젯에 보이는 문구는 전부 여기서 나가 기기 캐시(JSON) 안에 실린다 — 네이티브(RemoteViews)는
  // 한국어 문자열을 갖지 않는다. 캐시로 전달할 수 없는 세 개(위젯 선택기 이름·설명, 캐시가 아예
  // 없을 때의 한 줄)만 tool/generate_widget_resources.dart가 여기서 뽑아 XML 리소스로 쓴다.
  // 그러므로 어떤 문구든 출처는 이 파일 하나다.
  static const widgetName = '투두두두 할 일';
  static const widgetDescription = '남은 할 일을 홈 화면에서 보고 체크해요.';
  // 캐시가 아직 없거나(설치 직후) 판 번호를 모를 때. 빈 사각형을 보여 주지 않기 위한 마지막 줄이다.
  static const widgetNoCache = '앱을 한 번 열어 주세요';
  // 위젯 왼쪽 위의 머리 줄. 캐시가 없을 때·옛 캐시일 때·위젯 선택기 미리보기에서도 보여야 하므로
  // 생성기가 이 값을 `@string/todo_widget_header`로 떨군다(레이아웃의 기본값이다).
  static const widgetHeader = '할 일';
  // 개수는 **분자가 완료, 분모가 전체(미완료+완료)**인 분수 꼴이다(2026-11-18 오너가 직접 고른 꼴).
  // **낱말을 덧붙이지 않는다** — `할 일 2/5`가 확정 문구이고 `개`·`완료` 같은 글자를 넣지 않는다.
  static String widgetHeaderCount({required int done, required int total}) =>
      '$widgetHeader $done/$total';
  static const widgetLoggedOut = '로그인하면 할 일이 여기에 보여요';
  static const widgetLoading = '할 일을 불러오는 중이에요';
  static const widgetEmpty = '할 일이 없어요. 눌러서 추가해요';
  static const widgetAllDone = '할 일을 모두 끝냈어요';
  static const widgetFetchFailed = '할 일을 불러오지 못했어요. 눌러서 다시 시도해요';
  // 체크(쓰기)가 서버에 반영되지 않았을 때. 그 줄은 **선이 그어지지 않은 채** 목록에 그대로
  // 남는다(2026-11-18: 줄이 사라지지 않게 되면서 실패의 1차 신호가 "되살아남"에서 "바뀌지
  // 않음"으로 바뀌었다 — spec 추가 범위 2 F).
  //
  // 머리 줄에서 헤더와 가로를 나눠 쓰므로(design 6.1.2) 문구를 17자로 줄였다. **사실이 문장의
  // 맨 앞에** 오게 적는다 — 폭이 모자라 잘릴 때 꼬리가 잘려야 `체크하지 못했어요…`가 남는다.
  static const widgetCheckFailed = '체크하지 못했어요 · 앱에서 확인해요';
  static const widgetPendingLabel = '쓰는 중';
  // 네이티브가 숫자 하나를 끼우는 유일한 문자열. %d는 안드로이드 서식이라 그대로 둔다.
  static const widgetMoreFormat = '그 외 %d개';
  // 위젯은 낡을 수 있다는 전제를 사용자에게도 알리려고 "기준 시각"을 함께 적는다.
  //
  // 2026-11-18(추가 범위 2): 두 문구에서 **`할 일 ·`과 `지금은`을 덜어냈다.** 머리 줄이 이미
  // `할 일 2/5`를 들고 있어 한 줄에 같은 말이 두 번 보이고, 남는 가로가 약 190dp라 꼬리가
  // 잘린다(design 6.1.2의 폭 표).
  static String widgetNoteFresh(String time) => '$time 기준';
  static String widgetNoteStale(String time) => '못 불러왔어요 · $time 기준';
  static String widgetTime({
    required bool isAm,
    required int hour,
    required int minute,
  }) =>
      '${isAm ? '오전' : '오후'} $hour:${minute.toString().padLeft(2, '0')}';
  // 할 일 기한. 위젯은 **절대 시각**으로만 적는다(design 6.1.1) — 주기 갱신은 Dart를 깨우지 않고
  // 캐시를 다시 그리기만 하므로 `3시간 남음` 같은 상대 표현은 발행 시점에 굳어 **틀린 문장**이
  // 된다. 날을 가리키는 낱말(`오늘`·`내일`)도 쓰지 않는다: 자정을 넘기면 거짓이 되는데 그것을
  // 알려 주는 표시가 없다.
  //
  // **목록의 `todoDueRemaining`·`todoDuePassed`를 재사용하지 않는다.** 그쪽은 수량이 붙는 문구이고
  // (`3시간 지남`), 여기는 시각에 붙는 꼬리다(`오후 6:00 지남`). 한 상수를 둘이 나눠 쓰면 한쪽을
  // 고칠 때 다른 쪽이 조용히 함께 바뀐다(투두·대결 문구를 따로 두는 것과 같은 이유).
  //
  // 월·일·연에 0을 채우지 않는다(`1/5`). 시각은 widgetTime이 분만 두 자리로 적는다.
  static String widgetDueDate({
    required int month,
    required int day,
    required String time,
  }) =>
      '$month/$day $time';
  static String widgetDueDateYear({
    required int year,
    required int month,
    required int day,
    required String time,
  }) =>
      '$year/$month/$day $time';
  static String widgetDueOverdue(String due) => '$due 지남';
  // 할 일 화면 맨 위에 **처음 한 번만** 뜨는 홈 화면 노출 안내(spec 결정 기록 3: 가리기 설정은
  // 만들지 않고 앱에서 한 번 알린다).
  //
  // **위젯을 올렸는지 몰라도 사실인 문장**으로 적는다 — "위젯이 올라갔는지"를 알아내는 네이티브
  // 조회에 의존하면 설계가 플러그인 API 유무에 걸린다(design 7.1).
  // 2026-11-18에 기한이 더해져 **드러나는 것이 "제목과 기한" 둘**이 됐고, 문구도 그만큼 넓혔다.
  // 같은 날 추가 범위 2로 **끝낸 할 일과 개수**까지 드러나게 돼 한 번 더 넓혔다.
  //
  // **"봤음" 플래그 키는 바꾸지 않는다**(안내를 다시 띄우지 않는다). 이 앱은 아직 배포되지 않아
  // 그 안내를 닫은 사용자가 세상에 없고, 키를 바꾸면 "문구가 넓어질 때마다 모든 사용자에게 안내를
  // 다시 띄운다"는 선례가 생긴다 — 그쪽이 더 비싸다(design 7.2 (2)).
  static const widgetNoticeTitle = '홈 화면 위젯';
  static const widgetNotice =
      '홈 화면 위젯을 올리면 할 일 제목과 기한, 끝낸 할 일과 개수가 홈 화면에 그대로 보여요. '
      '런처 설정에 따라 잠금화면에도 보일 수 있어요.';
  static const widgetNoticeDismiss = '안내 닫기';
}
