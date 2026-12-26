/* Actual Firestore rules contract checks. No production project or credentials.
 * Default strict mode fails on EVERY policy violation, including known defects.
 * --mode=regression is diagnostic: known defects stay visible, new differences fail.
 * This uses Firebase Auth-style emulator JWTs, never Admin SDK for tested actions.
 */
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const {execFileSync} = require('node:child_process');
const root = path.resolve(__dirname, '../..');
const project = 'demo-alsheikh-hifz';
const host = process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:18081';
if (!/^127\.0\.0\.1:\d+$/.test(host)) throw Error('Only an isolated loopback Firestore emulator is allowed');
const mode = process.argv.find(x => x.startsWith('--mode='))?.split('=')[1] ?? 'strict';
if (!['strict', 'regression'].includes(mode)) throw Error('Unknown mode');
const out = path.resolve(root, '.codex-finalizer/firestore-policy');
fs.mkdirSync(out, {recursive:true});
const origin = `http://${host}`;
const db = `projects/${project}/databases/(default)/documents`;
const known = JSON.parse(fs.readFileSync(path.join(__dirname, 'firestore_policy_known_defects.json'), 'utf8'));
const cases = [];
const stamp = new Date('2026-11-01T10:00:00Z');
const future = new Date('2099-01-01T00:00:00Z');
const farFuture = new Date('2100-01-01T00:00:00Z');
const fields = value => Object.fromEntries(Object.entries(value).map(([key,v]) => [key, encode(v)]));
function encode(v) {
  if (v === null) return {nullValue:null};
  if (v instanceof Date) return {timestampValue:v.toISOString()};
  if (typeof v === 'string') return {stringValue:v};
  if (typeof v === 'boolean') return {booleanValue:v};
  if (typeof v === 'number') return Number.isInteger(v) ? {integerValue:String(v)} : {doubleValue:v};
  if (Array.isArray(v)) return {arrayValue:{values:v.map(encode)}};
  return {mapValue:{fields:fields(v)}};
}
function token(uid) {
  const part = value => Buffer.from(JSON.stringify(value)).toString('base64url');
  const seconds = Math.floor(Date.now()/1000);
  return `${part({alg:'none',typ:'JWT'})}.${part({iss:`https://securetoken.google.com/${project}`,aud:project,sub:uid,user_id:uid,iat:seconds-60,exp:seconds+3600,firebase:{sign_in_provider:'custom'},...(uid==='admin'?{admin:true}:{})})}.`;
}
async function request(url, uid, method='GET', body, fixture=false) {
  const headers = {'Content-Type':'application/json'};
  if (fixture) headers.Authorization = 'Bearer owner';
  else if (uid) headers.Authorization = `Bearer ${token(uid)}`;
  const r = await fetch(origin+url, {method,headers,body:body===undefined?undefined:JSON.stringify(body),signal:AbortSignal.timeout(30000)});
  const text = await r.text();
  return {status:r.status, body:text};
}
const doc = p => `/v1/${db}/${p}`;
const read = (p,u) => request(doc(p),u);
const remove = (p,u) => request(doc(p),u,'DELETE');
const create = (p,u,v) => request(doc(p)+'?currentDocument.exists=false',u,'PATCH',{fields:fields(v)});
const update = (p,u,v) => request(doc(p)+'?'+Object.keys(v).map(k=>'updateMask.fieldPaths='+encodeURIComponent(k)).join('&')+'&currentDocument.exists=true',u,'PATCH',{fields:fields(v)});
function write(p,v,mask,serverTimestampFields=[]) {
  return {
    update:{name:`${db}/${p}`,fields:fields(v)},
    ...(mask?{updateMask:{fieldPaths:Object.keys(v)}}:{}),
    ...(serverTimestampFields.length?{updateTransforms:serverTimestampFields.map(fieldPath=>({fieldPath,setToServerValue:'REQUEST_TIME'}))}:{})
  };
}
const batch = (u,writes) => request(`/v1/${db}:commit`,u,'POST',{writes});
const registerToken = (p,u,data) => batch(u,[write(p,data,false,['updatedAt'])]);
const query = (p,u,filters=[]) => {
  const segments=p.split('/'), collectionId=segments.pop();
  const parent=segments.length?`/${segments.join('/')}`:'';
  const where=filters.map(([field,op,value])=>({fieldFilter:{field:{fieldPath:field},op,value:encode(value)}}));
  return request(`/v1/${db}${parent}:runQuery`,u,'POST',{structuredQuery:{from:[{collectionId}],...(where.length?{where:where.length===1?where[0]:{compositeFilter:{op:'AND',filters:where}}}:{})}});
};
const orderedProgressQuery = async (uid) => {
  const result = await request(`/v1/${db}/competitions/c:runQuery`,uid,'POST',{
    structuredQuery:{
      from:[{collectionId:'progress'}],
      where:{fieldFilter:{field:{fieldPath:'cycleId'},op:'EQUAL',value:encode('cycle-1')}},
      orderBy:[
        {field:{fieldPath:'rankScore'},direction:'DESCENDING'},
        {field:{fieldPath:'completedCount'},direction:'DESCENDING'},
        {field:{fieldPath:'rankTieAt'},direction:'ASCENDING'},
      ],
    },
  });
  if (result.status !== 200) return result;
  const ids = JSON.parse(result.body).filter((item) => item.document)
    .map((item) => item.document.name.split('/').at(-1));
  if (ids.join(',') !== 'creator,other-peer,student') {
    throw Error(`Unexpected ranking order from Firestore: ${ids.join(',')}`);
  }
  return result;
};
const orderedProgressBoundaryQuery = async (uid, competitionId, cursor = null) => {
  const structuredQuery = {
    from: [{collectionId:'progress'}],
    where: {fieldFilter:{field:{fieldPath:'cycleId'},op:'EQUAL',value:encode(`${competitionId}-cycle`)}},
    orderBy: [
      {field:{fieldPath:'rankScore'},direction:'DESCENDING'},
      {field:{fieldPath:'completedCount'},direction:'DESCENDING'},
      {field:{fieldPath:'rankTieAt'},direction:'ASCENDING'},
      {field:{fieldPath:'__name__'},direction:'ASCENDING'},
    ],
    limit: 50,
    ...(cursor ? {startAt:{before:false,values:[
      {integerValue:'1'}, {integerValue:'1'}, {timestampValue:stamp.toISOString()},
      {referenceValue:`${db}/competitions/${competitionId}/progress/${cursor}`},
    ]}} : {}),
  };
  return request(`/v1/${db}/competitions/${competitionId}:runQuery`,uid,'POST',{structuredQuery});
};
const comp = (extra={}) => ({creatorId:'creator',creatorRole:'assistant',participants:['creator','student','peer','other-peer'],participantsCount:4,type:'hifz',isGlobal:false,verificationType:'peer',defaultVerificationRoute:'peers',cycleId:'cycle-1',status:'active',startPage:1,endPage:5,startDate:stamp,endDate:future,isRewarded:false,...extra});
const session = (extra={}) => ({studentId:'student',verifierId:'',isPeerSession:false,status:'pending',requestedAt:stamp,startPage:1,endPage:5,requiredPages:[1,2,3,4,5],mistakes:{},studentJoinTrackingEnabled:true,verificationRoute:'peers',cycleId:'cycle-1',...extra});
const initialProgress = (studentId, rank, cycleId='cycle-1') => ({
  studentId,rank,cycleId,completedPages:[],progressPercent:0,lastUpdated:stamp,
  vocalPagesCount:0,visualPagesCount:0,rankScore:0,completedCount:0,
});
const initialProgressWrite = (p, studentId, rank, cycleId) =>
  write(p,initialProgress(studentId,rank,cycleId),false,['rankTieAt']);
const completion = (extra={}) => ({status:'completed',endedAt:stamp,mistakes:{list:[]},qualityPassed:true,qualityScore:100,completedPages:[1],pageScores:{'1':100},...extra});
const acceptance = (u,peer=true) => ({status:'active',verifierId:u,isPeerSession:peer,startedAt:stamp});
const normal = {
  studentUid:'student',assistantUid:'linked',status:'active',assistantResponse:'accepted',
  planId:'plan',totalMistakes:0,criticalMistakes:0,startedAt:stamp,
};
const achievement = {assistantUid:'linked',sessionId:'perfect',planId:'plan',boardDocId:'board',partId:1,boardId:1,kind:'memorization',assignmentSource:'extra',verified:true,isPerfect:true,isRushed:false,verifiedAt:stamp};
function fixtures() {
  const legacy = comp(); delete legacy.defaultVerificationRoute;
  const docs = {
    'boards/b':{pageNumber:1}, 'tadabburAnswerKeys/b':{questions:[1],tadabburQuestions:[0]},
    'reciters/r':{name:'Test'}, 'feedbacks/f':{body:'Test'},
    'students/student':{name:'Test'}, 'students/student/evaluations/b':{score:100},
    'students/student/evaluations/b/mistakes/m':{severity:1,sessionId:'peer-session'},
    'students/student/readingStats/lifetime':{total:1},
    'students/student/readingPlanExtraProgress/reading_2026-11-01':{planId:'reading',dateKey:'2026-11-01',boardKeys:['1:1'],updatedAt:stamp},
    'students/student/memorizationProgressEvents/e':{page:1},
    'students/student/extraAchievements/a':achievement,
    'studyPlans/plan':{studentUid:'student',planType:'memorization',positions:[],isActive:true,createdAt:stamp},
    'studyPlans/reading':{studentUid:'student',planType:'reading',positions:[],isActive:true,createdAt:stamp},
    'notifications/n':{recipientUid:'student',senderUid:'linked',referenceId:'req',type:'sessionRequest',status:'unread'},
    'recitationRequests/req':{studentUid:'student',assistantUids:['linked'],claimedBy:null,status:'open',targetAssistantUid:'linked'},
    'settings/advanced_ai_config':{enabled:true}, 'settings/app_config':{enabled:true},
    'settings/public_app_config':{enabled:true}, 'settings/general':{enabled:true},
    'ai_gateway_events/e':{status:'ok'}, 'ai_gateway_stats_control/c':{status:'ok'},
    'metadata/pdf/pages/p':{number:1},
    'sessions/normal':normal, 'sessions/perfect':{...normal,status:'completed'},
    'sessions/peer-session':{studentUid:'student',assistantUid:'peer',status:'active'},
    'sessions/normal/messages/m':{senderUid:'student',text:'Test'},
    'studentRequests/link':{studentUid:'student',assistantUid:'linked',initiatorUid:'student',status:'pending',type:'relationship'},
    'studentRequests/recitation':{studentUid:'student',assistantUid:'linked',initiatorUid:'student',status:'pending',type:'recitation'},
    'users/student/notifications/n':{title:'Test'},
    'users/student/settings/routines':{plans:[]}, 'users/student/fcmTokens/t':{token:'t',platform:'web',updatedAt:stamp},
    'competitions/c':comp(), 'competitions/recitation':comp({type:'recitation',endPage:20}),
    'competitions/tadabbur':comp({
      creatorId:'admin',creatorRole:'admin',type:'tadabbur',isGlobal:true,
      participants:['admin','student'],participantsCount:2,cycleId:'td-cycle',
      manifestState:'ready',manifestCount:1,manifestHash:'public-hash',
    }),
    'competitions/tadabbur-preparing':comp({
      creatorId:'admin',creatorRole:'admin',type:'tadabbur',isGlobal:true,
      participants:['admin','student'],participantsCount:2,cycleId:'td-preparing',
      status:'preparing',manifestState:'preparing',
    }),
    'competitions/legacy':legacy, 'competitions/designated':{...legacy,verificationType:'designated',designatedAssistantId:'linked'},
    'competitions/join-expired':comp({participants:['creator','peer','other-peer'],participantsCount:3,isGlobal:true,endDate:stamp}),
    'competitions/expired':comp({status:'completed',endDate:stamp}),
    'competitions/reward-ready':comp({endDate:stamp}),
    'competitions/reward-finalizing':comp({status:'finalizing',endDate:stamp,rewardStartedAt:stamp}),
    'competitions/null-route':comp({defaultVerificationRoute:null}),
    'competitions/c/sessions/pending':session(),
    'competitions/c/sessions/target-peer':session({targetPeerUid:'peer'}),
    'competitions/c/sessions/assistant':session({verificationRoute:'assistants',targetAssistantUid:'linked'}),
    'competitions/c/sessions/active':session({status:'active',verifierId:'linked',verificationRoute:'assistants'}),
    'competitions/c/sessions/active-peer':session({status:'active',verifierId:'peer',isPeerSession:true}),
    'competitions/c/sessions/complete':session({status:'completed',verifierId:'peer',isPeerSession:true,completedPages:[1]}),
    'competitions/c/sessions/active/messages/m':{senderUid:'student',text:'Test'},
    'competitions/c/progress/student':{studentId:'student',completedPages:[1,2],progressPercent:40,rankScore:40,completedCount:2,rankTieAt:stamp,rank:1,cycleId:'cycle-1'},
    'competitions/c/progress/other-peer':{studentId:'other-peer',completedPages:[1,2,3],progressPercent:60,rankScore:60,completedCount:3,rankTieAt:stamp,rank:2,cycleId:'cycle-1'},
    'competitions/c/progress/creator':{studentId:'creator',completedPages:[1,2,3,4],progressPercent:80,rankScore:80,completedCount:4,rankTieAt:stamp,rank:3,cycleId:'cycle-1'},
    'competitions/recitation/progress/student':{studentId:'student',completedPages:[],progressPercent:0,rank:1,cycleId:'cycle-1'},
    'competitions/expired/progress/student':{studentId:'student',completedPages:[1],progressPercent:20},
    'competitions/expired/sessions/old':session(),
    'competitions/c/invitations/i':{invitedUid:'student',status:'pending'},
    'competitions/expired/history/h':{winners:[]},
    'competitions/tadabbur/tadabburCycles/td-cycle':{
      schemaVersion:1,cycleId:'td-cycle',status:'ready',totalEligiblePages:1,manifestHash:'public-hash',
    },
    'competitions/tadabbur/tadabburCycles/td-cycle/manifest/1':{
      pageNumber:1,questions:[{question:'سؤال؟',options:['نعم','لا']}],contentHash:'page-hash',
    },
    'competitions/tadabbur/tadabburCycles/td-cycle/answerKeys/1':{
      correctIndexes:[0],contentHash:'page-hash',answerKeyHash:'private-hash',
    },
    'competitions/tadabbur/tadabburCycles/td-cycle/attempts/student/pages/1':{
      schemaVersion:1,cycleId:'td-cycle',pageNumber:1,status:'in_progress',answers:{'0':1},
    },
    'competitions/tadabbur-preparing/tadabburCycles/td-preparing':{
      schemaVersion:1,cycleId:'td-preparing',status:'preparing',totalEligiblePages:1,
    },
    'competitions/tadabbur-preparing/tadabburCycles/td-preparing/manifest/1':{
      pageNumber:1,questions:[{question:'سؤال؟',options:['نعم','لا']}],contentHash:'page-hash',
    },
    'competitions/tadabbur-preparing/tadabburCycles/td-preparing/answerKeys/1':{
      correctIndexes:[0],contentHash:'page-hash',answerKeyHash:'private-hash',
    },
  };
  for (const u of ['student','linked','newassistant','unlinked','peer','other-peer','creator','outsider','admin','role-assistant','role-verifier']) {
    docs[`users/${u}`]={role:u==='admin'?'admin':u.startsWith('role-')?u.slice(5):'student',assistants:u==='student'?['linked','creator']:u==='linked'?['creator']:[],students:u==='linked'?['student']:[],name:u};
  }
  for (const u of ['student','linked','creator','outsider','admin']) {
    docs[`users/${u}/agreements/sessionChat`] = {version:1,acceptedAt:stamp};
  }
  return docs;
}
async function reset(overrides={}) {
  const cleared=await request(`/emulator/v1/projects/${project}/databases/(default)/documents`,null,'DELETE',undefined,true);
  if(cleared.status!==200) throw Error('Fixture reset failed: '+cleared.body);
  const seeded=await request(`/v1/${db}:commit`,null,'POST',{writes:Object.entries({...fixtures(),...overrides}).map(([p,v])=>write(p,v))},true);
  if(seeded.status!==200) throw Error('Fixture seed failed: '+seeded.body);
}
const add = (id,feature,desired,run,overrides={}) => cases.push({id,feature,desired,run,overrides});
const allow = (id,f,run,o) => add(id,f,200,run,o);
const deny = (id,f,run,o) => add(id,f,403,run,o);

// Content, authentication, owner settings, admin boundaries, and default deny.
for(const [p,f] of [['boards/b','boards'],['reciters/r','reciters'],['metadata/pdf/pages/p','metadata']]) {
  allow(`${f}.read`,f,()=>read(p,'student'));
  deny(`${f}.anonymous`,f,()=>read(p,null));
  allow(`${f}.admin-write`,f,()=>update(p,'admin',{name:'changed'}));
  deny(`${f}.student-write`,f,()=>update(p,'student',{name:'changed'}));
}
allow('tadabbur-answer-keys.admin-read','tadabbur-answer-keys',()=>read('tadabburAnswerKeys/b','admin'));
allow('tadabbur-answer-keys.admin-write','tadabbur-answer-keys',()=>update('tadabburAnswerKeys/b','admin',{questions:[0,1]}));
deny('tadabbur-answer-keys.participant-read','tadabbur-answer-keys',()=>read('tadabburAnswerKeys/b','student'));
deny('tadabbur-answer-keys.participant-write','tadabbur-answer-keys',()=>update('tadabburAnswerKeys/b','student',{questions:[0]}));
deny('tadabbur-answer-keys.participant-list','tadabbur-answer-keys',()=>query('tadabburAnswerKeys','student'));
deny('tadabbur-answer-keys.anonymous-read','tadabbur-answer-keys',()=>read('tadabburAnswerKeys/b',null));
allow('tadabbur-manifest.member-read','tadabbur-manifest',()=>read('competitions/tadabbur/tadabburCycles/td-cycle/manifest/1','student'));
allow('tadabbur-manifest.member-list','tadabbur-manifest',()=>query('competitions/tadabbur/tadabburCycles/td-cycle/manifest','student'));
deny('tadabbur-manifest.outsider-read','tadabbur-manifest',()=>read('competitions/tadabbur/tadabburCycles/td-cycle/manifest/1','outsider'));
deny('tadabbur-manifest.anonymous-read','tadabbur-manifest',()=>read('competitions/tadabbur/tadabburCycles/td-cycle/manifest/1',null));
deny('tadabbur-manifest.preparing-read','tadabbur-manifest',()=>read('competitions/tadabbur-preparing/tadabburCycles/td-preparing/manifest/1','student'));
deny('tadabbur-manifest.member-write','tadabbur-manifest',()=>update('competitions/tadabbur/tadabburCycles/td-cycle/manifest/1','student',{contentHash:'forged'}));
allow('tadabbur-attempt.owner-read','tadabbur-attempts',()=>read('competitions/tadabbur/tadabburCycles/td-cycle/attempts/student/pages/1','student'));
deny('tadabbur-attempt.other-member-read','tadabbur-attempts',()=>read('competitions/tadabbur/tadabburCycles/td-cycle/attempts/student/pages/1','admin'));
deny('tadabbur-attempt.outsider-read','tadabbur-attempts',()=>read('competitions/tadabbur/tadabburCycles/td-cycle/attempts/student/pages/1','outsider'));
deny('tadabbur-attempt.anonymous-read','tadabbur-attempts',()=>read('competitions/tadabbur/tadabburCycles/td-cycle/attempts/student/pages/1',null));
deny('tadabbur-attempt.client-create','tadabbur-attempts',()=>create('competitions/tadabbur/tadabburCycles/td-cycle/attempts/student/pages/2','student',{schemaVersion:1,cycleId:'td-cycle',pageNumber:2,status:'passed'}));
deny('tadabbur-attempt.client-update','tadabbur-attempts',()=>update('competitions/tadabbur/tadabburCycles/td-cycle/attempts/student/pages/1','student',{status:'passed'}));
deny('tadabbur-attempt.client-delete','tadabbur-attempts',()=>remove('competitions/tadabbur/tadabburCycles/td-cycle/attempts/student/pages/1','student'));
deny('tadabbur-keys.participant-read','tadabbur-answer-keys',()=>read('competitions/tadabbur/tadabburCycles/td-cycle/answerKeys/1','student'));
deny('tadabbur-keys.admin-read','tadabbur-answer-keys',()=>read('competitions/tadabbur/tadabburCycles/td-cycle/answerKeys/1','admin'));
deny('tadabbur-keys.admin-write','tadabbur-answer-keys',()=>update('competitions/tadabbur/tadabburCycles/td-cycle/answerKeys/1','admin',{correctIndexes:[1]}));
const validFeedback = {
  text:'ملاحظة صحيحة', imageUrl:null, userId:'student', username:'طالب', createdAt:stamp,
};
deny('feedback.client-create.legacy-text','feedback',()=>create('feedbacks/new','student',validFeedback));
deny('feedback.client-create.unauthenticated','feedback',()=>create('feedbacks/anonymous',null,validFeedback));
deny('feedback.client-create.admin','feedback',()=>create('feedbacks/admin','admin',validFeedback));
deny('feedback.client-create.spoofed-user','feedback',()=>create('feedbacks/spoofed','student',{...validFeedback,userId:'other'}));
deny('feedback.client-create.external-image','feedback',()=>create('feedbacks/external-image','student',{...validFeedback,imageUrl:'https://example.com/track.png'}));
deny('feedback.client-create.extra-field','feedback',()=>create('feedbacks/extra','student',{...validFeedback,admin:true}));
deny('feedback.client-create.long-text','feedback',()=>create('feedbacks/long','student',{...validFeedback,text:'x'.repeat(3001)}));
deny('server-rate-limits.student-read','server-rate-limits',()=>read('serverRateLimits/ai_hash','student'));
deny('server-rate-limits.student-create','server-rate-limits',()=>create('serverRateLimits/ai_hash','student',{tokens:12,updatedAtMs:stamp.getTime()}));
deny('server-rate-limits.admin-write','server-rate-limits',()=>update('serverRateLimits/ai_hash','admin',{tokens:12}));
allow('feedback.admin-read','feedback',()=>read('feedbacks/f','admin'));
allow('feedback.admin-delete','feedback',()=>remove('feedbacks/f','admin'));
deny('feedback.student-read','feedback',()=>read('feedbacks/f','student'));
deny('feedback.admin-update','feedback',()=>update('feedbacks/f','admin',{body:'changed'}));
for(const [p,f] of [['users/student/settings/routines','routines'],['users/student/notifications/n','legacy-notifications'],['users/student/fcmTokens/t','fcm']]) {
  const save = u=>f==='fcm'?registerToken(p,u,{token:'t',platform:'mobile'}):update(p,u,{enabled:true});
  allow(`${f}.owner-read`,f,()=>read(p,'student'));
  allow(`${f}.owner-write`,f,()=>save('student'));
  deny(`${f}.other-read`,f,()=>read(p,'linked'));
  deny(`${f}.other-write`,f,()=>save('linked'));
  deny(`${f}.anonymous`,f,()=>read(p,null));
}
deny('fcm.admin-read','fcm',()=>read('users/student/fcmTokens/t','admin'));
const newTokenPath='users/student/fcmTokens/new';
const webToken={token:'new',platform:'web'};
allow('fcm.owner-create','fcm',()=>registerToken(newTokenPath,'student',webToken));
deny('fcm.other-create','fcm',()=>registerToken(newTokenPath,'linked',webToken));
deny('fcm.client-time','fcm',()=>create(newTokenPath,'student',{...webToken,updatedAt:stamp}));
deny('fcm.missing-time','fcm',()=>create(newTokenPath,'student',webToken));
deny('fcm.invalid-update','fcm',()=>update('users/student/fcmTokens/t','student',{platform:'mobile'}));
for(const [name,data] of [
  ['extra',{...webToken,enabled:true}],['missing-platform',{token:'new'}],
  ['platform',{...webToken,platform:'desktop'}],['missing-token',{platform:'web'}],
  ['type',{...webToken,token:1}],['empty',{...webToken,token:''}],
  ['oversized',{...webToken,token:'x'.repeat(4097)}],['mismatch',{...webToken,token:'other'}],
]) deny(`fcm.${name}`,'fcm',()=>registerToken(newTokenPath,'student',data));
allow('routines.admin-write','routines',()=>update('users/student/settings/routines','admin',{enabled:true}));
for(const p of ['advanced_ai_config','app_config','general']) {
  const f=`settings-${p}`;
  allow(`${f}.admin-read`,f,()=>read(`settings/${p}`,'admin'));
  allow(`${f}.admin-write`,f,()=>update(`settings/${p}`,'admin',{enabled:false}));
  deny(`${f}.student-write`,f,()=>update(`settings/${p}`,'student',{enabled:false}));
  (p==='general'?allow:deny)(`${f}.student-read`,f,()=>read(`settings/${p}`,'student'));
}
allow('settings.public-anonymous','settings-public',()=>read('settings/public_app_config',null));
deny('settings.public-anonymous-write','settings-public',()=>update('settings/public_app_config',null,{enabled:false}));
for(const p of ['ai_gateway_events/e','ai_gateway_stats_control/c']) {
  allow(`${p}.admin-read`,'ai-telemetry',()=>read(p,'admin'));
  deny(`${p}.client-read`,'ai-telemetry',()=>read(p,'student'));
  deny(`${p}.admin-write`,'ai-telemetry',()=>update(p,'admin',{status:'changed'}));
}
for(const p of ['unknown/doc','competitions/c/cycles/one','students/student/recitation_history/one']) {
  deny(`${p}.default-deny`,'unmatched-paths',()=>create(p,'admin',{value:1}));
}

// Users/relationships are the trust root used by almost every other feature.
allow('publicProfile.read','publicProfiles',()=>read('publicProfiles/other','student'),{
  'publicProfiles/other':{
    uid:'other',fullName:'Other',username:'other',profilePictureUrl:null,
    isPublicAssistant:false,updatedAt:stamp,
  },
});
deny('publicProfile.client-write','publicProfiles',()=>create('publicProfiles/student','student',{
  uid:'student',fullName:'Student',username:'student',isPublicAssistant:false,
}));
deny('publicProfile.admin-client-write','publicProfiles',()=>create('publicProfiles/admin','admin',{
  uid:'admin',fullName:'Admin',username:'admin',isPublicAssistant:false,
}));
deny('notifications.client-create','notifications',()=>create('notifications/client','student',{
  recipientUid:'linked',senderUid:'student',senderName:'Student',type:'sessionRequest',
  title:'Request',body:'Please respond',referenceId:'session-1',status:'unread',createdAt:stamp,
}));
deny('studentRequests.relationship-client-create','student-requests',()=>create('studentRequests/relationship-client','student',{
  studentUid:'student',studentName:'Student',assistantUid:'linked',assistantName:'Linked',
  initiatorUid:'student',type:'relationship',status:'pending',createdAt:stamp,
}));
deny('studentRequests.public-search-client-create','student-requests',()=>create('studentRequests/public-client','student',{
  studentUid:'student',studentName:'Student',studentGender:'ذكر',assistantUid:'',assistantName:'',
  initiatorUid:'student',type:'public_search',status:'pending',createdAt:stamp,
}));
allow('studentRequests.recitation-client-create','student-requests',()=>create('studentRequests/recitation-client','student',{
  studentUid:'student',studentName:'Student',assistantUid:'linked',initiatorUid:'student',
  type:'recitation',status:'pending',createdAt:stamp,
}));
// Batch 1 fix A (B1-01, B1-02, B1-10).
const limitedQuery = (collectionId,u,filters=[],limit,orderBy,direction='ASCENDING') => {
  const where=filters.map(([field,op,value])=>({fieldFilter:{field:{fieldPath:field},op,value:field==='__name__'&&op!=='IN'?{referenceValue:`${db}/${collectionId}/${value}`}:field==='__name__'?{arrayValue:{values:value.map(v=>({referenceValue:`${db}/${collectionId}/${v}`}))}}:encode(value)}}));
  return request(`/v1/${db}:runQuery`,u,'POST',{structuredQuery:{from:[{collectionId}],
    ...(where.length?{where:where.length===1?where[0]:{compositeFilter:{op:'AND',filters:where}}}:{}),
    ...(orderBy?{orderBy:[{field:{fieldPath:orderBy},direction}]}:{}),
    ...(limit!==undefined?{limit}:{})}});
};
const sentOfferSeed = {'studentRequests/offer':{studentUid:'student',assistantUid:'linked',initiatorUid:'linked',type:'relationship',status:'pending'}};
allow('studentRequests.sent-offers.party-query','student-requests',()=>query('studentRequests','linked',[
  ['initiatorUid','EQUAL','linked'],['assistantUid','EQUAL','linked'],['type','EQUAL','relationship'],['status','IN',['pending','rejected']],
]),sentOfferSeed);
deny('studentRequests.sent-offers.unconstrained-query','student-requests',()=>query('studentRequests','linked',[
  ['initiatorUid','EQUAL','linked'],['type','EQUAL','relationship'],['status','IN',['pending','rejected']],
]),sentOfferSeed);
const publicSearchSeed = {
  'studentRequests/public':{studentUid:'student',studentName:'Student',studentGender:'ذكر',assistantUid:'',assistantName:'',initiatorUid:'student',type:'public_search',status:'pending',createdAt:stamp},
  'publicProfiles/linked':{uid:'linked',username:'linked',isPublicAssistant:true,gender:'ذكر'},
  'publicProfiles/creator':{uid:'creator',username:'creator',isPublicAssistant:true,gender:'أنثى'},
  'publicProfiles/outsider':{uid:'outsider',username:'outsider',isPublicAssistant:false,gender:'ذكر'},
  'publicProfiles/peer':{uid:'peer',username:'peer',isPublicAssistant:true,gender:''},
};
const publicTabQuery = (uid,gender) => query('studentRequests',uid,[
  ['type','EQUAL','public_search'],['status','EQUAL','pending'],['studentGender','EQUAL',gender],
]);
allow('studentRequests.public-search.public-assistant-same-gender','student-requests',()=>publicTabQuery('linked','ذكر'),publicSearchSeed);
allow('studentRequests.public-search.public-assistant-empty-gender-as-male','student-requests',()=>publicTabQuery('peer','ذكر'),publicSearchSeed);
deny('studentRequests.public-search.public-assistant-other-gender','student-requests',()=>publicTabQuery('creator','ذكر'),publicSearchSeed);
const publicTabWindowQuery = (uid,gender) => limitedQuery('studentRequests',uid,[
  ['type','EQUAL','public_search'],['status','EQUAL','pending'],['studentGender','EQUAL',gender],
  ['createdAt','GREATER_THAN',new Date('2026-10-31T10:00:00Z')],
],50,'createdAt');
allow('studentRequests.public-search.window-limit-50','student-requests',()=>publicTabWindowQuery('linked','ذكر'),publicSearchSeed);
deny('studentRequests.public-search.window-limit-50-other-gender','student-requests',()=>publicTabWindowQuery('creator','ذكر'),publicSearchSeed);
deny('studentRequests.public-search.non-public-user','student-requests',()=>publicTabQuery('outsider','ذكر'),publicSearchSeed);
deny('studentRequests.public-search.no-profile','student-requests',()=>publicTabQuery('admin2','ذكر'),publicSearchSeed);
deny('studentRequests.public-search.unfiltered-gender','student-requests',()=>query('studentRequests','linked',[
  ['type','EQUAL','public_search'],['status','EQUAL','pending'],
]),publicSearchSeed);
deny('studentRequests.public-search.get-by-non-public','student-requests',()=>read('studentRequests/public','outsider'),publicSearchSeed);
allow('studentRequests.public-search.own-request','student-requests',()=>query('studentRequests','student',[
  ['studentUid','EQUAL','student'],['type','EQUAL','public_search'],['status','EQUAL','pending'],
]),publicSearchSeed);
allow('publicProfile.list.uid-chunk-limit-10','publicProfiles',()=>limitedQuery('publicProfiles','student',[['uid','IN',['linked','creator']]],10),publicSearchSeed);
allow('publicProfile.list.docid-chunk-limit-10','publicProfiles',()=>limitedQuery('publicProfiles','student',[['__name__','IN',['linked','creator']]],10),publicSearchSeed);
allow('publicProfile.list.username-prefix-limit-10','publicProfiles',()=>limitedQuery('publicProfiles','student',[['username','GREATER_THAN_OR_EQUAL','li'],['username','LESS_THAN_OR_EQUAL','li']],10,'username'),publicSearchSeed);
deny('publicProfile.list.unbounded','publicProfiles',()=>limitedQuery('publicProfiles','student'),publicSearchSeed);
deny('publicProfile.list.large-page','publicProfiles',()=>limitedQuery('publicProfiles','student',[],50),publicSearchSeed);
deny('publicProfile.list.uid-chunk-no-limit','publicProfiles',()=>limitedQuery('publicProfiles','student',[['uid','IN',['linked','creator']]]),publicSearchSeed);
deny('socialQuotas.client-read','social-quotas',()=>read('socialQuotas/r_student_20261101','student'));
deny('socialQuotas.client-write','social-quotas',()=>create('socialQuotas/r_student_20261101','student',{
  count:1,expiresAt:future,
}));
allow('users.profile','users',()=>update('users/student','student',{name:'changed',notificationSoundEnabled:true}));
allow('users.registration','users',()=>create('users/new','new',{name:'New',assistants:[],students:[]}));
const validRegistration = {
  fullName:'New User', gender:'female',
  assistants:[], students:[], isPublicAssistant:false, quranicCv:'', createdAt:stamp,
};
allow('users.registration.allowed-fields','users',()=>create('users/allowed-fields','allowed-fields',validRegistration));
deny('users.registration.direct-username','users',()=>create('users/new','new',{...validRegistration,username:'new'}));
deny('users.registration.forged-uid','users',()=>create('users/new','new',{...validRegistration,uid:'other'}));
deny('users.self-update.direct-username','users',()=>update('users/student','student',{username:'new'}));
deny('users.admin-update.direct-username','users',()=>update('users/student','admin',{username:'new'}));
deny('profileUsernames.client-read','users',()=>read('profileUsernames/new','student'),{'profileUsernames/new':{uid:'student'}});
deny('profileUsernames.client-write','users',()=>create('profileUsernames/new','student',{uid:'student'}));
deny('users.registration.private-email','users',()=>create('users/new','new',{...validRegistration,email:'new@example.com'}));
deny('users.registration.ai-override','users',()=>create('users/ai-override','ai-override',{...validRegistration,aiOverrideStatus:'enabled'}));
deny('users.registration.is-suspended','users',()=>create('users/is-suspended','is-suspended',{...validRegistration,isSuspended:false}));
deny('users.registration.badges','users',()=>create('users/badges','badges',{...validRegistration,badges:[]}));
allow('users.registration.routines','users',()=>create('users/routines','routines',{...validRegistration,routines:{}}));
allow('users.self-update.full-name','users',()=>update('users/student','student',{fullName:'Updated Name'}));
const oldProfile = {'users/student':{
  uid:'student', username:'student', role:'student', legacyFlag:true,
  email:'old@example.com', profilePictureUrl:'avatar', nonComplianceCount:3,
}};
for (const [name,payload] of Object.entries({
  profile:{isPublicAssistant:true,quranicCv:'سيرة'},
  cached:{username:'student',isPublicAssistant:false,quranicCv:'',profilePictureUrl:'https://example.com/p'},
  avatar:{profilePictureUrl:'avatar2'},
  schedule:{recitationSchedule:{sunday:['10:00']},scheduleCompleted:true},
  sound:{notificationSoundEnabled:false},
  routines:{routines:{reading:{enabled:true}}},
})) {
  allow('users.writer.'+name,'users',()=>update('users/student','student',payload),oldProfile);
  deny('users.inject.'+name,'users',()=>update('users/student','student',{...payload,newPrivilege:true}),oldProfile);
}
allow('users.writer.remove-avatar','users',()=>request(doc('users/student')+'?updateMask.fieldPaths=profilePictureUrl',
  'student','PATCH',{fields:{}}),oldProfile);
for (const [suffix,seed] of [['first',{}],['existing',oldProfile]]) {
  allow('users.writer.cancel-'+suffix,'users',()=>batch('student',[{transform:{
    document:db+'/users/student',fieldTransforms:[{fieldPath:'nonComplianceCount',increment:encode(1)}],
  }}]),seed);
}
deny('users.counter-reset','users',()=>update('users/student','student',{nonComplianceCount:0}),oldProfile);
deny('users.counter-jump','users',()=>update('users/student','student',{nonComplianceCount:5}),oldProfile);
deny('users.legacy-change','users',()=>update('users/student','student',{legacyFlag:false}),oldProfile);
deny('users.self-ai','users',()=>update('users/student','student',{aiOverrideStatus:true}));
allow('users.admin-ai','users',()=>batch('admin',[write('users/student',{aiOverrideStatus:true},true)]));
allow('users.admin-lift','users',()=>update('users/student','admin',{isSuspended:false,warningCount:0}));
for (const actor of ['student','admin','linked']) {
  deny('users.delete-'+actor,'users',()=>remove('users/student',actor));
}
deny('users.recreate-by-replacement','users',()=>batch('student',[write('users/student',validRegistration)]));
deny('users.cached-registration','users',()=>create('users/new','new',{
  ...validRegistration,uid:'new',username:'new',email:'old@example.com',
}));
deny('users.recreate-after-fence','users',()=>create('users/new','new',validRegistration),{
  'accountDeletionFences/new':{createdAt:stamp},
});
const legacyEmailProfile = {'users/student':{role:'student',email:'legacy@example.com'}};
allow('users.legacy-email-unrelated-update','users',()=>update('users/student','student',{fullName:'Updated Name'}),legacyEmailProfile);
allow('users.legacy-email-removal','users',()=>request(doc('users/student')+'?updateMask.fieldPaths=email',
  'student','PATCH',{fields:{}}),legacyEmailProfile);
deny('users.private-email-reintroduction','users',()=>update('users/student','student',{email:'test@example.com'}));
deny('users.private-email-change','users',()=>update('users/student','student',{email:'test@example.com'}),legacyEmailProfile);
deny('users.admin-private-email','users',()=>update('users/student','admin',{email:'test@example.com'}));
deny('users.self-update.warning-count','users',()=>update('users/student','student',{warningCount:0}));
deny('users.self-update.consecutive-warnings','users',()=>update('users/student','student',{consecutiveWarnings:0}));
deny('users.self-update.suspended-until','users',()=>update('users/student','student',{suspendedUntil:stamp}));
deny('users.self-update.rushed-sessions-count','users',()=>update('users/student','student',{rushedSessionsCount:0}));
deny('users.self-update.redemption-progress','users',()=>update('users/student','student',{redemptionProgress:0}));
allow('users.admin-role','users',()=>update('users/student','admin',{role:'assistant'}));
deny('users.self-promote','users',()=>update('users/student','student',{role:'admin'}));
deny('users.stale-admin-claim','users',()=>update('users/student','admin',{role:'assistant'}),{'users/admin':{role:'student'}});
// Users read: owner, the student's assistants, and admins only. Other users'
// identity comes from publicProfiles. Covers the student-card, assistant-list
// and recitation/hifz flows that the client now reads through publicProfiles.
allow('users.read.self','users',()=>read('users/student','student'));
allow('users.read.assistant-of-student','users',()=>read('users/student','creator'));
allow('users.read.admin','users',()=>read('users/student','admin'));
deny('users.read.unrelated-user','users',()=>read('users/student','outsider'));
deny('users.read.peer-of-competition','users',()=>read('users/student','peer'));
deny('users.read.student-reads-assistant-doc','users',()=>read('users/linked','student'));
allow('users.query.assistant-students','users',()=>query('users','creator',[['assistants','ARRAY_CONTAINS','creator']]));
deny('users.query.unfiltered-list','users',()=>query('users','outsider'));
deny('users.query.other-assistants-list','users',()=>query('users','outsider',[['assistants','ARRAY_CONTAINS','creator']]));
deny('users.register-admin','users',()=>create('users/new','new',{role:'admin',assistants:[]}));
deny('users.inject-assistant','relationships',()=>update('users/student','outsider',{assistants:['linked','outsider']}));
deny('users.linked-change-role','users',()=>update('users/student','linked',{role:'admin'}));
deny('users.forge-badges','rewards',()=>update('users/student','outsider',{badges:[{type:'gold'}],badgesCount:1}));
allow('relationships.student-link','relationships',()=>batch('student',[
  write('users/student',{assistants:['linked','creator','newassistant'],relationshipRequestId:'new-link'},true),
  write('studentRequests/new-link',{status:'completed'},true),
]),{'studentRequests/new-link':{studentUid:'student',assistantUid:'newassistant',initiatorUid:'student',type:'relationship',status:'accepted'},'users/newassistant':{role:'student',assistants:[],students:[]}});
deny('relationships.assistant-students-mirror-write-denied','relationships',()=>batch('student',[
  write('users/student',{assistants:['linked','creator','newassistant'],relationshipRequestId:'new-link'},true),
  write('users/newassistant',{students:['student'],relationshipRequestId:'new-link'},true),
  write('studentRequests/new-link',{status:'completed'},true),
]),{'studentRequests/new-link':{studentUid:'student',assistantUid:'newassistant',initiatorUid:'student',type:'relationship',status:'accepted'},'users/newassistant':{role:'student',assistants:[],students:[]}});
deny('relationships.old-client-link-without-request-id','relationships',()=>update(
  'users/student','student',{assistants:['linked','creator','legacy-app']},
));
allow('relationships.assistant-unlink','relationships',()=>batch('linked',[
  write('users/student',{assistants:['creator']},true),
]),{'users/linked':{role:'student',assistants:[],students:['student']}});
allow('relationships.student-unlink','relationships',()=>batch('student',[
  write('users/student',{assistants:['creator']},true),
]),{'users/linked':{role:'student',assistants:[],students:['student']}});
allow('relationships.legacy-assistant-unlink-forward-only','relationships',()=>batch('linked',[
  write('users/student',{assistants:['creator']},true),
]),{'users/linked':{role:'student',assistants:[],students:[]}});
deny('relationships.students-mirror-only-unlink-denied','relationships',()=>batch('student',[
  write('users/linked',{students:[]},true),
]),{'users/student':{role:'student',assistants:['creator'],students:[]}});
deny('relationships.unrelated-update','relationships',()=>update('users/student','unlinked',{name:'changed'}));
deny('relationships.client-create-request.rejected','relationships',()=>create('studentRequests/new','linked',{studentUid:'student',assistantUid:'linked',initiatorUid:'linked',type:'relationship',status:'pending'}));
allow('relationships.accept-request','relationships',()=>update('studentRequests/link','linked',{status:'accepted'}));
allow('relationships.reject-request','relationships',()=>update('studentRequests/link','linked',{status:'rejected'}));
allow('relationships.cancel-request','relationships',()=>remove('studentRequests/link','student'));
deny('relationships.hijack-request','relationships',()=>update('studentRequests/link','outsider',{assistantUid:'outsider',status:'accepted'}));

const deletionFenceCases = 'account-deletion-fence';
const fencedStudent = {'accountDeletionFences/student':{createdAt:stamp}};
deny('deletion-fence.profile-create',deletionFenceCases,()=>create('users/new','new',validRegistration),{
  'accountDeletionFences/new':{createdAt:stamp},
});
allow('deletion-fence.other-profile-create',deletionFenceCases,()=>create('users/new','new',validRegistration),fencedStudent);
for (const [actor, change] of [
  ['student',{fullName:'Updated Name'}],
  ['linked',{assistants:['creator']}],
  ['admin',{role:'assistant'}],
]) {
  allow(`deletion-fence.profile-update-before-${actor}`,deletionFenceCases,()=>update('users/student',actor,change));
  deny(`deletion-fence.profile-update-after-${actor}`,deletionFenceCases,()=>update('users/student',actor,change),fencedStudent);
}
allow('deletion-fence.other-profile-update',deletionFenceCases,()=>update('users/peer','peer',{fullName:'Peer'}),fencedStudent);
for (const [collection, docId, data, actors] of [
  ['fcmTokens','t',{platform:'mobile'},['student']],
  ['settings','routines',{enabled:true},['student','admin']],
]) {
  const save = (operation,uid,id,actor)=> {
    const path=`users/${uid}/${collection}/${id}`;
    return collection==='fcmTokens'?registerToken(path,actor,{...data,token:id}):operation(path,actor,data);
  };
  for (const actor of actors) {
    deny(`deletion-fence.${collection}-create-${actor}`,deletionFenceCases,
      ()=>save(create,'student','new',actor),fencedStudent);
    deny(`deletion-fence.${collection}-update-${actor}`,deletionFenceCases,
      ()=>save(update,'student',docId,actor),fencedStudent);
  }
  allow(`deletion-fence.other-${collection}-create`,deletionFenceCases,
    ()=>save(create,'peer','new','peer'),fencedStudent);
  allow(`deletion-fence.other-${collection}-update`,deletionFenceCases,
    ()=>save(update,'peer',docId,'peer'),{
      ...fencedStudent,[`users/peer/${collection}/${docId}`]:collection==='fcmTokens'
        ?{token:docId,platform:'web',updatedAt:stamp}:{enabled:false},
    });
}
for (const [collection, existingId, newId, data] of [
  ['accountDeletionFences','student','peer',{createdAt:stamp}],
  ['accountDeletionAvatarUploads/student/active','save-1','save-2',{state:'saving'}],
]) {
  const existing = `${collection}/${existingId}`;
  const seed = {[existing]:data};
  const label = collection.split('/')[0];
  for (const actor of ['student','linked','admin']) {
    const id = `deletion-fence.${label}-${actor}`;
    deny(`${id}-get`,deletionFenceCases,()=>read(existing,actor),seed);
    deny(`${id}-list`,deletionFenceCases,()=>query(collection,actor),seed);
    deny(`${id}-create`,deletionFenceCases,()=>create(`${collection}/${newId}`,actor,data),seed);
    deny(`${id}-update`,deletionFenceCases,()=>update(existing,actor,{tampered:true}),seed);
    deny(`${id}-delete`,deletionFenceCases,()=>remove(existing,actor),seed);
  }
}

// Evaluation, stats, study plans: preserve normal/linked assistant behavior.
for(const [p,f] of [['students/student','student-profile'],['students/student/evaluations/b','evaluations'],['students/student/readingStats/lifetime','reading-stats']]) {
  for(const u of ['student','linked','admin']) allow(`${f}.${u}-write`,f,()=>update(p,u,{score:90}));
  deny(`${f}.outsider-write`,f,()=>update(p,'outsider',{score:90}));
  deny(`${f}.removed-assistant`,f,()=>update(p,'linked',{score:90}),{'users/student':{role:'student',assistants:[]}});
}
allow('mistakes.linked-write','mistakes',()=>update('students/student/evaluations/b/mistakes/m','linked',{severity:2}));
deny('mistakes.unlinked-active','mistakes',()=>update('students/student/evaluations/b/mistakes/m','peer',{severity:2}));
const mistakePath = 'students/student/evaluations/b/mistakes/';
const regularMistake = {sessionId:'normal',boardDocId:'b',boardNumber:1,pageNumber:1,
  severity:1,paths:[{points:[{x:0.9,y:0.9}]}],timestamp:stamp,markCount:1};
for (const [name,action] of [
  ['create',()=>create(mistakePath+'new','linked',regularMistake)],
  ['update',()=>update(mistakePath+'m','linked',{severity:2})],
  ['delete',()=>remove(mistakePath+'m','linked')],
]) {
  const seed = {[mistakePath+'m']:regularMistake};
  allow('mistakes.current-'+name,'mistakes',action,seed);
  deny('mistakes.detached-'+name,'mistakes',action,{...seed,'users/student':{role:'student',assistants:[]}});
}
deny('mistakes.outsider-write','mistakes',()=>update('students/student/evaluations/b/mistakes/m','outsider',{severity:2}));
deny('mistakes.outsider-delete','mistakes',()=>remove('students/student/evaluations/b/mistakes/m','outsider'));
const studyGroup = 'ordinary-study-data';
allow('ordinary-study-data.profile-get-signed-in',studyGroup,()=>read('students/student','outsider'));
deny('ordinary-study-data.profile-get-anonymous',studyGroup,()=>read('students/student',null));
const removedLink = {'users/student':{role:'student',assistants:[]}};
allow('ordinary-study-data.link-current',studyGroup,()=>read('users/student','linked'));
deny('ordinary-study-data.link-removed',studyGroup,()=>read('users/student','linked'),removedLink);
deny('ordinary-study-data.link-peer',studyGroup,()=>read('users/student','peer'));
const evaluationChunk = uid => request(`/v1/${db}/students/student:runQuery`,uid,'POST',{
  structuredQuery:{
    from:[{collectionId:'evaluations'}],
    where:{fieldFilter:{field:{fieldPath:'__name__'},op:'IN',value:{arrayValue:{
      values:Array.from({length:30},(_,i)=>({
        referenceValue:`${db}/students/student/evaluations/${i===0?'b':'board'+i}`,
      })),
    }}}},
  },
});
for (const [name, operation] of [
  ['evaluation-get', (uid)=>read('students/student/evaluations/b',uid)],
  ['evaluation-list', (uid)=>query('students/student/evaluations',uid)],
  ['mistake-get', (uid)=>read('students/student/evaluations/b/mistakes/m',uid)],
  ['mistake-list', (uid)=>query('students/student/evaluations/b/mistakes',uid)],
  ['evaluation-chunk', evaluationChunk],
  ['mistake-session', uid=>query('students/student/evaluations/b/mistakes',uid,[['sessionId','EQUAL','peer-session']])],
]) {
  // linked has role student. peer is the active verifier for this exact mistake.
  for (const uid of ['student','linked','admin'])
    allow(`${studyGroup}.${name}-${uid}`,studyGroup,()=>operation(uid));
  for (const uid of ['outsider','peer',null])
    deny(`${studyGroup}.${name}-${uid ?? 'anonymous'}`,studyGroup,()=>operation(uid));
  deny(`${studyGroup}.${name}-removed`,studyGroup,()=>operation('linked'),removedLink);
}
// BoardFinalizer.publish merges the summary and creates its replay marker atomically.
function publishBoard(uid) {
  const summary = write('students/student/evaluations/b',{
    boardDocId:'b',totalMistakes:0,healedMistakes:0,masteryPercent:100,
    lastSessionAt:stamp,nextReviewAt:future,severityCounts:{0:0,1:0,2:0,3:0},status:'perfect',
  },true,['lastReadAt']);
  for (const fieldPath of ['sessionCount','recitationCount'])
    summary.updateTransforms.push({fieldPath,increment:encode(1)});
  return batch(uid,[summary,write('students/student/memorizationProgressEvents/session-b',{
    studentUid:'student',boardDocId:'b',sessionId:'session',obligations:[],isPerfect:true,
  },false,['appliedAt'])]);
}
allow('ordinary-study-data.publish-linked',studyGroup,()=>publishBoard('linked'));
deny('ordinary-study-data.publish-removed',studyGroup,()=>publishBoard('linked'),removedLink);
deny('ordinary-study-data.publish-peer',studyGroup,()=>publishBoard('peer'));
const planFilter = [['studentUid','EQUAL','student']];
const socialPlans = [...planFilter,['isActive','EQUAL',true]];
const activePlans = type => [...socialPlans,['planType','EQUAL',type]];
const planReads = {
  get:uid=>read('studyPlans/plan',uid),
  social:uid=>query('studyPlans',uid,socialPlans),
  history:uid=>limitedQuery('studyPlans',uid,planFilter,undefined,'createdAt','DESCENDING'),
  cached:uid=>query('studyPlans',uid,activePlans('memorization')),
  ...Object.fromEntries(['reading','memorization'].map(type=>[type,
    uid=>limitedQuery('studyPlans',uid,activePlans(type),1,'createdAt','DESCENDING')])),
};
for (const [name,run] of Object.entries(planReads)) {
  // linked and creator both have role student. Creator is not in the session.
  for (const uid of ['student','linked','creator','admin']) {
    allow('plans.'+name+'-'+uid,'study-plans',()=>run(uid));
  }
  for (const uid of [null,'outsider','role-assistant','peer']) {
    deny('plans.'+name+'-'+uid,'study-plans',()=>run(uid));
  }
  deny('plans.'+name+'-detached','study-plans',()=>run('linked'),removedLink);
  deny('plans.'+name+'-public-helper','study-plans',()=>run('unlinked'),{
    'sessions/normal':{...normal,assistantUid:'unlinked'},
  });
}
deny('plans.unscoped','study-plans',()=>query('studyPlans','linked',[['isActive','EQUAL',true]]));
const newPlan = {
  studentUid:'student',planType:'memorization',positions:[{id:'p',partId:1}],
  isActive:true,notes:null,targetParts:[1],calendarTimeZoneId:'Asia/Riyadh',
  startDate:stamp,startDateKey:'2026-11-01',createdAt:stamp,updatedAt:stamp,
};
allow('plans.student-create','study-plans',()=>create('studyPlans/new','student',newPlan));
allow('plans.assistant-create','study-plans',()=>create('studyPlans/new','linked',{...newPlan,planType:'reading',targetParts:null}));
deny('plans.detached-create','study-plans',()=>create('studyPlans/new','linked',newPlan),removedLink);
deny('plans.outsider-create','study-plans',()=>create('studyPlans/new','outsider',newPlan));
allow('plans.full-route','study-plans',()=>create('studyPlans/new','student',{
  ...newPlan,positions:Array.from({length:30},(_,i)=>({partId:i+1})),
  targetParts:Array.from({length:30},(_,i)=>i+1),notes:'ن'.repeat(8192),
}));
allow('plans.legacy-calendar','study-plans',()=>update('studyPlans/plan','creator',{
  calendarTimeZoneId:'Asia/Riyadh',startDateKey:'2026-11-01',
  positions:[{partId:1,nextNewScheduleDateKey:'2026-11-01'}],
}),{'studyPlans/plan':{studentUid:'student',isActive:true,positions:[{partId:1}],startDate:'2026-11-01',oldField:true}});
allow('plans.edit-clear-notes','study-plans',()=>{
  const op=write('studyPlans/plan',{positions:newPlan.positions,startDate:stamp,
    startDateKey:'2026-11-01',targetParts:[1],calendarTimeZoneId:'Asia/Riyadh'},true,['updatedAt']);
  op.updateMask.fieldPaths.push('notes');
  return batch('student',[op]);
},{'studyPlans/plan':{...newPlan,notes:'old'}});
allow('plans.deactivate','study-plans',()=>update('studyPlans/plan','student',{isActive:false,updatedAt:stamp}));
const legacyPlanSeed={'studyPlans/plan':{
  ...newPlan,planType:'legacy',notes:'x'.repeat(8193),targetParts:'old',positions:'old',
  calendarTimeZoneId:42,startDateKey:'20261101',updatedAt:'old',isActive:true,
}};
allow('plans.legacy-progress','study-plans',()=>update('studyPlans/plan','student',{
  positions:newPlan.positions,updatedAt:stamp,
}),legacyPlanSeed);
allow('plans.legacy-backfill','study-plans',()=>update('studyPlans/plan','linked',{
  calendarTimeZoneId:'Asia/Riyadh',startDateKey:'2026-11-01',
  positions:[{partId:1,nextNewScheduleDateKey:'2026-11-01'}],
}),legacyPlanSeed);
allow('plans.legacy-deactivate','study-plans',()=>update('studyPlans/plan','student',{
  isActive:false,updatedAt:stamp,
}),legacyPlanSeed);
deny('plans.legacy-change-oversized-notes','study-plans',()=>update('studyPlans/plan','student',{
  positions:newPlan.positions,notes:'y'.repeat(8193),
}),legacyPlanSeed);
for (const [name,change] of Object.entries({
  unknown:{extra:true},type:{planType:'other'},positions:{positions:{}},parts:{targetParts:'1'},
  notes:{notes:42},active:{isActive:1},zone:{calendarTimeZoneId:42},day:{startDateKey:'20261101'},
  start:{startDate:false},updated:{updatedAt:'now'},created:{createdAt:'now'},
  'many-positions':{positions:Array(65).fill({})},'many-parts':{targetParts:Array(65).fill(1)},
  'long-notes':{notes:'x'.repeat(8193)},
})) {
  deny('plans.create-'+name,'study-plans',()=>create('studyPlans/new','student',{...newPlan,...change}));
  deny('plans.update-'+name,'study-plans',()=>update('studyPlans/plan','linked',change));
}
for (const key of ['studentUid','createdAt','planType','positions','isActive','updatedAt']) {
  const incomplete = {...newPlan};
  delete incomplete[key];
  deny('plans.missing-'+key,'study-plans',()=>create('studyPlans/new','student',incomplete));
}
for (const [field,value] of Object.entries({studentUid:'peer',planType:'reading',createdAt:future})) {
  deny('plans.immutable-'+field,'study-plans',()=>update('studyPlans/plan','student',{[field]:value}));
  deny('plans.remove-'+field,'study-plans',()=>request(doc('studyPlans/plan')+'?updateMask.fieldPaths='+field,
    'student','PATCH',{fields:{}}));
}
allow('plans.assistant-update','study-plans',()=>update('studyPlans/plan','linked',{notes:'changed'}));
deny('plans.outsider-update','study-plans',()=>update('studyPlans/plan','outsider',{notes:'changed'}));
deny('plans.reassign-owner','study-plans',()=>update('studyPlans/plan','outsider',{studentUid:'outsider'}));
const extraRoot='students/student/readingPlanExtraProgress/';
const dailyPath=extraRoot+'reading_2026-11-01';
const daily={planId:'reading',dateKey:'2026-11-01',boardKeys:['1:1','1:2'],updatedAt:stamp};
const nextDay={...daily,dateKey:'2026-11-02'};
const addDay=(data,uid='student')=>create(extraRoot+data.planId+'_'+data.dateKey,uid,data);
for(const u of ['student','linked','creator','admin']) {
  allow('reading-extra.'+u,'reading-extra',()=>batch(u,[write(dailyPath,daily)]));
  allow('reading-extra.create-'+u,'reading-extra',()=>addDay(nextDay,u));
}
allow('reading-extra.retry','reading-extra',()=>update(dailyPath,'student',daily),{[dailyPath]:daily});
for (const [name,old] of Object.entries({missing:{},'non-list':{boardKeys:'old'}})) {
  const seed={[dailyPath]:{planId:daily.planId,dateKey:daily.dateKey,updatedAt:stamp,...old}};
  allow('reading-extra.repair-'+name,'reading-extra',()=>batch('student',[
    write(dailyPath,{planId:daily.planId,dateKey:daily.dateKey,boardKeys:daily.boardKeys},false,['updatedAt']),
  ]),seed);
  deny('reading-extra.invalid-repair-'+name,'reading-extra',()=>update(dailyPath,'student',{boardKeys:[]}),seed);
}
allow('reading-extra.full-book','reading-extra',()=>addDay({...nextDay,
  boardKeys:Array.from({length:604},(_,i)=>'1:'+(i+1))}));
deny('reading-extra.outsider','reading-extra',()=>update(dailyPath,'outsider',daily));
deny('reading-extra.detached','reading-extra',()=>update(dailyPath,'linked',daily),removedLink);
deny('reading-extra.delete','reading-extra',()=>remove(dailyPath,'student'));
deny('reading-extra.bad-id','reading-extra',()=>create(extraRoot+'wrong','student',nextDay));
deny('reading-extra.no-plan','reading-extra',()=>addDay({...nextDay,planId:'missing'}));
deny('reading-extra.foreign','reading-extra',()=>addDay(nextDay),{'studyPlans/reading':{...newPlan,studentUid:'peer'}});
deny('reading-extra.delete-plan-in-batch','reading-extra',()=>batch('student',[
  write(dailyPath,daily),{delete:db+'/studyPlans/reading'},
]));
for(const dateKey of ['2026-1-01','2026-13-01','2026-11-32','20261101']) {
  deny('reading-extra.invalid-'+dateKey,'reading-extra',()=>addDay({...nextDay,dateKey}));
}
for(const [name,change] of Object.entries({
  'bad-type':{boardKeys:'invalid'},'extra-field':{injected:true},empty:{boardKeys:[]},
  duplicates:{boardKeys:['1:1','1:1']},timestamp:{updatedAt:1},
  oversized:{boardKeys:Array.from({length:1025},(_,i)=>'1:'+(i+1))},
})) {
  deny('reading-extra.'+name,'reading-extra',()=>update(dailyPath,'student',change));
  deny('reading-extra.create-'+name,'reading-extra',()=>addDay({...nextDay,...change}));
}
deny('reading-extra.change-plan','reading-extra',()=>update(dailyPath,'student',{planId:'plan'}));
deny('reading-extra.change-day','reading-extra',()=>update(dailyPath,'student',{dateKey:nextDay.dateKey}));
deny('reading-extra.replace','reading-extra',()=>update(dailyPath,'student',{boardKeys:['1:2','1:3']}));
deny('reading-extra.stale-merge','reading-extra',()=>update(dailyPath,'linked',{boardKeys:['1:1','1:3']}),{[dailyPath]:daily});
allow('reading-extra.merged-retry','reading-extra',()=>update(dailyPath,'linked',{boardKeys:['1:1','1:2','1:3']}),{[dailyPath]:daily});
allow('events.create','progress-events',()=>create('students/student/memorizationProgressEvents/new','linked',{page:1}));
allow('events.read','progress-events',()=>read('students/student/memorizationProgressEvents/e','student'));
deny('events.outsider-create','progress-events',()=>create('students/student/memorizationProgressEvents/new','outsider',{page:1}));
deny('events.immutable','progress-events',()=>update('students/student/memorizationProgressEvents/e','student',{page:2}));
deny('events.delete','progress-events',()=>remove('students/student/memorizationProgressEvents/e','admin'));
allow('achievements.create','extra-achievements',()=>create('students/student/extraAchievements/new','linked',achievement));
allow('achievements.read','extra-achievements',()=>read('students/student/extraAchievements/a','student'));
allow('achievements.timestamp','extra-achievements',()=>update('students/student/extraAchievements/a','linked',{verifiedAt:future}));
deny('achievements.student-self-award','extra-achievements',()=>create('students/student/extraAchievements/new','student',{...achievement,assistantUid:'student'}));
deny('achievements.not-perfect','extra-achievements',()=>create('students/student/extraAchievements/new','linked',achievement),{'sessions/perfect':{...normal,status:'completed',totalMistakes:1}});
deny('achievements.rewrite','extra-achievements',()=>update('students/student/extraAchievements/a','linked',{isPerfect:false}));
deny('achievements.delete','extra-achievements',()=>remove('students/student/extraAchievements/a','admin'));

// Ordinary recitation is a different contract from competition recitation.
const regularPath = 'sessions/normal';
const pendingRegular = {
  studentUid:'student',assistantUid:'linked',status:'pending',assistantResponse:'none',
  totalMistakes:0,criticalMistakes:0,
};
const pendingFixture = {[regularPath]:{...pendingRegular,requestedAt:stamp,proposedTime:future}};
const rescheduledFixture = {[regularPath]:{
  ...pendingFixture[regularPath],assistantResponse:'rescheduled',assistantProposedTime:new Date(Date.now()+10*60*1000),
}};
const detachedRegular = {'users/student':{role:'student',assistants:[]}};
const directPath = 'studentRequests/recitation';
const directSeed = {studentUid:'student',studentName:'Student',assistantUid:'linked',
  initiatorUid:'student',type:'recitation',createdAt:stamp};
const acceptedDirect = {[directPath]:{...directSeed,status:'accepted',sessionId:'normal'}};
for (const [status,uid] of [['rejected','linked'],['cancelled','student'],['expired','student']]) {
  const change = () => update(directPath,uid,{status});
  allow('direct.pending-'+status,'student-requests',change,{[directPath]:{...directSeed,status:'pending'}});
  deny('direct.detached-accepted-'+status,'student-requests',change,{...acceptedDirect,...detachedRegular});
  deny('direct.replace-session-'+status,'student-requests',()=>update(directPath,uid,{status,sessionId:'new'}),{
    [directPath]:{...directSeed,status:'pending',sessionId:'normal'},
  });
  for (const source of ['accepted','rejected','cancelled','expired']) {
    if (source === status) continue;
    deny('direct.'+source+'-to-'+status,'student-requests',change,{[directPath]:{...directSeed,status:source}});
  }
}
deny('direct.replace-accepted-session','student-requests',()=>update(directPath,'linked',{sessionId:'new'}),acceptedDirect);
const finalizingFixture = {[regularPath]:{...normal,status:'finalizing',finalizingAt:stamp}};
const createRegular = (extra={},times=['requestedAt'],uid='student') =>
  batch(uid,[write('sessions/new',{...pendingRegular,...extra},false,times)]);
const directRegular = (extra={},times=['startedAt']) => batch('linked',[
  write('studentRequests/recitation',{status:'accepted',sessionId:'new'},true),
  write('sessions/new',{...pendingRegular,requestId:'recitation',status:'active',
    assistantResponse:'accepted',...extra},false,times),
]);
const changeRegular = (uid,data,times=[],deleted=[]) => {
  const op=write(regularPath,data,true,times);
  op.updateMask.fieldPaths.push(...deleted);
  return batch(uid,[op]);
};
const acceptRegular = {status:'active',assistantResponse:'accepted'};
const rejectRegular = {status:'rejected',assistantResponse:'rejected'};
const proposeRegular = {assistantResponse:'rescheduled',assistantProposedTime:farFuture};
const confirmRegular = () => changeRegular('student',acceptRegular,['startedAt'],['proposedTime','assistantProposedTime']);
const finalizeRegular = () => changeRegular('linked',{status:'finalizing'},['finalizingAt']);
const finishRegular = (extra={},uid='linked',times=['endedAt']) => changeRegular(uid,{
  status:'completed',totalMistakes:0,criticalMistakes:0,completedBoardDocIds:['b'],...extra,
},times);
const cancelRegular = (uid='student',cancelledBy=uid) => changeRegular(uid,{status:'cancelled',cancelledBy});

allow('normal.student-create','normal-sessions',()=>createRegular());
allow('normal.student-create-options','normal-sessions',()=>createRegular({boardDocId:'b',partId:1,proposedTime:future,message:'test'}));
deny('normal.create-for-student','normal-sessions',()=>createRegular({},['requestedAt'],'linked'));
deny('normal.create-detached','normal-sessions',()=>createRegular(),detachedRegular);
deny('normal.create-backdated','normal-sessions',()=>createRegular({requestedAt:stamp},[]));
allow('normal.assistant-create','normal-sessions',()=>directRegular());
allow('normal.direct-part','normal-sessions',()=>directRegular({partId:1}));
deny('normal.direct-backdated','normal-sessions',()=>directRegular({startedAt:stamp},[]));
deny('normal.direct-missing-start','normal-sessions',()=>directRegular({},[]));
deny('normal.direct-without-acceptance','normal-sessions',()=>batch('linked',[
  write('sessions/new',{...pendingRegular,requestId:'recitation',status:'active',assistantResponse:'accepted'},false,['startedAt']),
]));
deny('normal.direct-rollback','normal-sessions',async()=>{
  const result=await directRegular({recurrenceSourceRequestId:'forged'});
  const original=await read('studentRequests/recitation','linked');
  const data=JSON.parse(original.body).fields;
  if(data.status.stringValue!=='pending' || data.sessionId || (await read('sessions/new','admin')).status!==404) {
    throw Error('Rejected acceptance consumed the request or created a session');
  }
  return result;
});
deny('normal.direct-detached','normal-sessions',()=>directRegular(),detachedRegular);
deny('normal.direct-other-student','normal-sessions',()=>directRegular({studentUid:'peer'}));
deny('normal.direct-replay','normal-sessions',()=>directRegular(),{
  'studentRequests/recitation':{studentUid:'student',assistantUid:'linked',status:'accepted',type:'recitation',sessionId:'old'},
});
for(const [key,value] of Object.entries({
  totalMistakes:1,criticalMistakes:-1,segments:[],planId:'plan',recurringRenewed:true,endedAt:stamp,
})) {
  deny('normal.pending-inject-'+key,'normal-sessions',()=>createRegular({[key]:value}));
  deny('normal.direct-inject-'+key,'normal-sessions',()=>directRegular({[key]:value}));
}
allow('normal.accept','normal-sessions',()=>changeRegular('linked',acceptRegular,['startedAt']),pendingFixture);
allow('normal.reject','normal-sessions',()=>changeRegular('linked',rejectRegular),pendingFixture);
allow('normal.reschedule','normal-sessions',()=>changeRegular('linked',proposeRegular),pendingFixture);
allow('normal.confirm','normal-sessions',confirmRegular,rescheduledFixture);
deny('normal.confirm-too-early','normal-sessions',confirmRegular,{
  [regularPath]:{...rescheduledFixture[regularPath],assistantProposedTime:farFuture},
});
deny('normal.self-accept','normal-sessions',confirmRegular,pendingFixture);
deny('normal.confirm-retains-time','normal-sessions',()=>changeRegular('student',acceptRegular,['startedAt']),rescheduledFixture);
deny('normal.detached-confirm','normal-sessions',confirmRegular,{...rescheduledFixture,...detachedRegular});
deny('normal.student-reject','normal-sessions',()=>changeRegular('student',rejectRegular),pendingFixture);
deny('normal.student-propose','normal-sessions',()=>changeRegular('student',proposeRegular),pendingFixture);
deny('normal.invalid-proposal','normal-sessions',()=>changeRegular('linked',{...proposeRegular,assistantProposedTime:1}),pendingFixture);
deny('normal.accept-backdated','normal-sessions',()=>changeRegular('linked',{...acceptRegular,startedAt:stamp}),pendingFixture);
deny('normal.accept-unlinked','normal-sessions',()=>changeRegular('linked',acceptRegular,['startedAt']),{...pendingFixture,...detachedRegular});
for(const [field,value,actor,other] of [
  ['isStudentMuted',true,'student','linked'],['isMicRequested',false,'linked','student'],
  ['currentBoardIndex',0,'linked','student'],
]) {
  const control = () => changeRegular(actor,{[field]:value});
  allow('normal.control-'+field,'normal-sessions',control);
  deny('normal.wrong-actor-'+field,'normal-sessions',()=>changeRegular(other,{[field]:value}));
  deny('normal.pending-'+field,'normal-sessions',control,pendingFixture);
  deny('normal.finalizing-'+field,'normal-sessions',control,finalizingFixture);
  deny('normal.invalid-'+field,'normal-sessions',()=>changeRegular(actor,{[field]:-1}));
}
allow('normal.finalize','normal-sessions',finalizeRegular);
deny('normal.mutate-evidence','normal-sessions',()=>changeRegular('linked',{
  isMicRequested:true,requestId:'other',planType:'review',segments:[],
}),{[regularPath]:{...normal,requestId:'original',planType:'memorization',segments:[{partId:1}]}});
deny('normal.mic-unlinked','normal-sessions',()=>changeRegular('linked',{isMicRequested:true}),detachedRegular);
deny('normal.index-fraction','normal-sessions',()=>changeRegular('linked',{currentBoardIndex:0.5}));
deny('normal.finalize-missing-time','normal-sessions',()=>changeRegular('linked',{status:'finalizing'}));
deny('normal.finalize-unlinked','normal-sessions',finalizeRegular,detachedRegular);
deny('normal.finalize-again','normal-sessions',finalizeRegular,finalizingFixture);
deny('normal.finalize-student','normal-sessions',()=>changeRegular('student',{status:'finalizing'},['finalizingAt']));
deny('normal.finalize-backdated','normal-sessions',()=>changeRegular('linked',{status:'finalizing',finalizingAt:stamp}));
allow('normal.complete','normal-sessions',()=>finishRegular({completedBoardDocIds:[]}));
allow('normal.complete-finalizing','normal-sessions',()=>finishRegular({notes:'ok',totalMistakes:2,criticalMistakes:1}),finalizingFixture);
deny('normal.complete-pending','normal-sessions',()=>finishRegular(),pendingFixture);
deny('normal.complete-unlinked','normal-sessions',()=>finishRegular(),{...finalizingFixture,...detachedRegular});
deny('normal.complete-backdated','normal-sessions',()=>finishRegular({endedAt:stamp},'linked',[]));
deny('normal.complete-missing-time','normal-sessions',()=>finishRegular({},'linked',[]));
deny('normal.complete-missing-boards','normal-sessions',()=>changeRegular('linked',{
  status:'completed',totalMistakes:0,criticalMistakes:0,
},['endedAt']));
for(const uid of ['student','creator','outsider']) {
  deny('normal.complete-by-'+uid,'normal-sessions',()=>finishRegular({},uid));
}
for(const [id,extra] of Object.entries({
  negative:{totalMistakes:-1},critical:{criticalMistakes:1},negativeCritical:{criticalMistakes:-1},
  fractional:{totalMistakes:1.5},fractionalCritical:{totalMistakes:1,criticalMistakes:0.5},
  notes:{notes:null},boards:{completedBoardDocIds:'b'},student:{studentUid:'peer'},
  assistant:{assistantUid:'creator'},start:{startedAt:future},request:{requestId:'other'},
  plan:{planId:'other'},segments:{segments:[]},recurrence:{recurringRenewed:true},
})) {
  deny('normal.complete-invalid-'+id,'normal-sessions',()=>finishRegular(extra));
}
allow('normal.cancel','normal-sessions',()=>cancelRegular());
allow('normal.cancel-pending','normal-sessions',()=>cancelRegular('linked'),pendingFixture);
allow('normal.cancel-unlinked','normal-sessions',()=>cancelRegular('linked'),detachedRegular);
deny('normal.cancel-finalizing-student','normal-sessions',()=>cancelRegular(),finalizingFixture);
deny('normal.cancel-finalizing-assistant','normal-sessions',()=>cancelRegular('linked'),finalizingFixture);
allow('normal.cancel-finalizing-unlinked','normal-sessions',()=>cancelRegular(),{...finalizingFixture,...detachedRegular});
deny('normal.cancel-impersonation','normal-sessions',()=>cancelRegular('student','linked'));
deny('normal.cancel-outsider','normal-sessions',()=>cancelRegular('outsider'));
deny('normal.cancel-with-ended-at','normal-sessions',()=>changeRegular('student',{status:'cancelled',cancelledBy:'student'},['endedAt']));
for(const status of ['completed','rejected','cancelled','expired']) {
  const terminal = {[regularPath]:{...normal,status}};
  deny('normal.reopen-'+status,'normal-sessions',()=>changeRegular('linked',acceptRegular,['startedAt']),terminal);
  for(const uid of ['student','linked']) {
    deny('normal.delete-'+status+'-'+uid,'normal-sessions',()=>remove(regularPath,uid),terminal);
  }
}
// Exercise both serializations of concurrent writes, including an offline replay.
// Cancellation can only win before the approval starts.
for(const [first,second,winner,fixture=finalizingFixture] of [
  [cancelRegular,finishRegular,'cancelled',{}],[finishRegular,cancelRegular,'completed'],
  [finishRegular,finishRegular,'completed'],
]) {
  deny('normal.'+winner+'-then-'+second.name,'normal-sessions',async()=>{
    const initial=await first();
    if(initial.status!==200) throw Error(initial.body);
    const result=await second();
    const stored=await read(regularPath,'student');
    if(JSON.parse(stored.body).fields.status.stringValue!==winner) throw Error('Terminal state changed');
    return result;
  },fixture);
}
deny('normal.outsider-complete','normal-sessions',()=>update('sessions/normal','outsider',{status:'completed'}));
deny('normal.hijack-actors','normal-sessions',()=>update('sessions/normal','outsider',{assistantUid:'outsider',status:'completed'}));
for (const [kind, path, participants] of [
  ['normal', 'sessions/normal/messages', ['student','linked','admin']],
  ['competition', 'competitions/c/sessions/active/messages', ['student','linked','creator','admin']],
]) {
  const feature = `${kind}-chat`;
  const parent = path.slice(0,-'/messages'.length);
  const active = fixtures()[parent];
  const send = uid => write(`${path}/queued`,{senderUid:uid,text:'Test'},false,['createdAt']);
  const cancel = write(parent,{status:'cancelled',cancelledBy:'student'},true,
    kind==='normal'?[]:['endedAt']);
  allow(`${kind}.chat-cancel-alone`,feature,()=>batch('student',[cancel]));
  deny(`${kind}.chat-cancel-and-send`,feature,()=>batch('student',[cancel,send('student')]));
  allow(`${kind}.chat-peer`,feature,()=>batch('peer',[send('peer')]),{
    [parent]:kind==='normal'?{...normal,assistantUid:'peer'}:session(acceptance('peer')),
    'users/peer/agreements/sessionChat':{version:1,acceptedAt:stamp},
  });
  deny(`${kind}.chat-no-terms`,feature,()=>batch('peer',[send('peer')]),{
    [parent]:{...active,[kind==='normal'?'assistantUid':'verifierId']:'peer'},
  });
  deny(`${kind}.chat-blocked`,feature,()=>batch('student',[send('student')]),{
    'users/linked/blockedUsers/student':{blockedAt:stamp},
  });
  deny(`${kind}.chat-forged-sender`,feature,()=>batch('student',[send('linked')]));
  for (const uid of participants) {
    for (const status of ['pending','finalizing','completed','cancelled']) {
      const closed = {[parent]:{...active,status}};
      deny(`${kind}.chat-${status}-${uid}`,feature,()=>batch(uid,[send(uid)]),closed);
      if (status==='completed' || status==='cancelled') {
        allow(`${kind}.chat-history-${status}-${uid}`,feature,()=>read(`${path}/m`,uid),closed);
      }
    }
    allow(`${kind}.chat-create-participant-${uid}`,feature,()=>batch(uid,[
      write(`${path}/new-${uid}`,{senderUid:uid,text:'Test'},false,['createdAt']),
    ]));
    allow(`${kind}.chat-history-participant-${uid}`,feature,()=>read(`${path}/m`,uid));
  }
  for (const uid of ['outsider', null]) {
    const actor = uid ?? 'anonymous';
    deny(`${kind}.chat-create-outsider-${actor}`,feature,()=>batch(uid,[
      write(`${path}/new-${actor}`,{senderUid:uid,text:'Test'},false,['createdAt']),
    ]));
    deny(`${kind}.chat-history-outsider-${actor}`,feature,()=>read(`${path}/m`,uid));
  }
  deny(`${kind}.chat-query-outsider`,feature,()=>query(path,'outsider'));
  deny(`${kind}.chat-update-disabled`,feature,()=>update(`${path}/m`,'student',{text:'edited'}));
  deny(`${kind}.chat-delete-disabled`,feature,()=>remove(`${path}/m`,'student'));
}
for (const route of ['assistants','peers','legacy']) {
  const path = 'competitions/c/sessions/typed';
  const pending = session();
  const parent = comp();
  if (route==='legacy') {
    delete pending.verificationRoute;
    delete parent.defaultVerificationRoute;
  } else {
    pending.verificationRoute = route;
    if (route==='assistants') pending.targetAssistantUid = 'linked';
  }
  const createRequest = extra => {
    const payload = {...pending,...extra};
    delete payload.requestedAt;
    return batch('student',[write(path,payload,false,['requestedAt'])]);
  };
  const feature = 'competition-sessions';
  const id = `request-type.${route}`;
  const fixture = type => ({'competitions/c':{...parent,type}});
  for (const type of ['recitation','hifz']) {
    allow(`${id}.${type}`,feature,()=>createRequest({competitionType:type}),fixture(type));
    deny(`${id}.wrong-${type}`,feature,()=>createRequest({competitionType:type}),
      fixture(type==='hifz'?'recitation':'hifz'));
  }
  allow(`${id}.omitted`,feature,()=>createRequest({}),fixture('recitation'));
  deny(`${id}.null`,feature,()=>createRequest({competitionType:null}),fixture('hifz'));
  deny(`${id}.unsupported`,feature,()=>createRequest({competitionType:'other'}),fixture('other'));
  const peer = route!=='assistants';
  const verifierId = peer?'peer':'linked';
  const typed = {...pending,competitionType:'recitation'};
  const seeded = {
    ...fixture('recitation'),[path]:typed,
    // The verifier assists the student but is not a student of the creator.
    'users/linked':{role:'student',assistants:[],students:['student']},
  };
  const accept = extra => batch(verifierId,[write(path,{
    status:'active',verifierId,isPeerSession:peer,...extra,
  },true,['startedAt'])]);
  allow(`${id}.accept`,feature,()=>accept({}),seeded);
  deny(`${id}.change-on-accept`,feature,()=>accept({competitionType:'hifz'}),seeded);
  deny(`${id}.add-on-accept`,feature,()=>accept({competitionType:'recitation'}),{...seeded,[path]:pending});
  deny(`${id}.remove-on-cancel`,feature,()=>batch('student',[{
    ...write(path,{status:'cancelled',cancelledBy:'student'},true,['endedAt','cancelledAt']),
    updateMask:{fieldPaths:['status','cancelledBy','competitionType']},
  }]),seeded);
  if (!peer) {
    deny(`${id}.hidden-parent`,feature,()=>read('competitions/c',verifierId),seeded);
    allow(`${id}.open`,feature,()=>read(path,verifierId),seeded);
    allow(`${id}.reopen`,feature,()=>read(path,verifierId),{
      ...seeded,[path]:{...typed,...acceptance(verifierId,false)},
    });
  }
}
const chatAgreement = 'users/student/agreements/sessionChat';
const studentBlocksLinked = 'users/student/blockedUsers/linked';
const existingBlock = {[studentBlocksLinked]:{blockedAt:stamp}};
allow('chat-safety.agreement-read-own','normal-chat',()=>read(chatAgreement,'student'));
allow('chat-safety.agreement-write-terms','normal-chat',()=>batch('student',[
  write(chatAgreement,{version:1},true,['acceptedAt']),
]));
deny('chat-safety.agreement-read-other','normal-chat',()=>read(chatAgreement,'outsider'));
deny('chat-safety.agreement-write-wrong-version','normal-chat',()=>batch('student',[
  write(chatAgreement,{version:2},true,['acceptedAt']),
]));
allow('chat-safety.block-write-own','normal-chat',()=>batch('student',[write(studentBlocksLinked,{},false,['blockedAt'])]));
allow('chat-safety.block-read-own','normal-chat',()=>read(studentBlocksLinked,'student'),existingBlock);
allow('chat-safety.block-delete-own','normal-chat',()=>remove(studentBlocksLinked,'student'),existingBlock);
deny('chat-safety.moderation-queue-private','normal-chat',()=>query('sessionChatReports','admin'));
const requestPath = 'recitationRequests/req';
const requestCreate = {
  studentUid:'student',studentName:'Student',assistantUids:['linked','creator'],
  targetAssistantUid:'linked',claimedBy:null,status:'open',
  segments:[{partId:1,boardIds:[1]}],sessionType:'memorization',totalPages:1,
  isRecurring:false,pendingAcceptance:null,queuedAcceptances:[],needsPlanRefresh:false,
  planId:'plan',planType:'memorization',planSelectionMode:'none',
};
const scheduled = {...requestCreate,createdAt:stamp,scheduledAt:future};
const scheduleClaim = {status:'scheduled_accepted',claimedBy:'linked',assistantName:'Linked'};
const renewal = {...scheduled,...scheduleClaim,isRecurring:true,recurringDays:[4],needsPlanRefresh:true,
  recurrenceSourceRequestId:'previous',sessionId:null};
const refresh = {segments:[{partId:2,boardIds:[2,3]}],totalPages:2,needsPlanRefresh:false};
const requestCase = (expect,id,run,data,extra={}) => expect('normal-request.'+id,'normal-requests',run,
  {...extra,[requestPath]:data});
const submitRequest = (overrides={},transforms=['createdAt']) => batch('student',[
  write('recitationRequests/new',{...requestCreate,...overrides},false,transforms),
]);
const changeRequest = (uid,patch,transforms=[]) => batch(uid,[write(requestPath,patch,true,transforms)]);
const refreshRequest = (patch={},uid='student') => changeRequest(uid,{...refresh,...patch},['planRefreshedAt']);
allow('normal-request.create','normal-requests',()=>submitRequest());
allow('normal-request.create.active-account','normal-requests',()=>submitRequest({availableUntil:future}));
allow('normal-request.create.scheduled','normal-requests',()=>submitRequest({
  scheduledAt:future,isRecurring:true,recurringDays:[4],needsPlanRefresh:true,planSelectionMode:'scheduled',
}));
deny('normal-request.create.suspended-account','normal-requests',()=>submitRequest(),{
  'users/student':{role:'student',assistants:['linked','creator'],students:[],name:'student',isSuspended:true},
});
const freshAcceptance=()=>({assistantUid:'linked',assistantName:'linked',acceptedAt:new Date(),expiresAt:new Date(Date.now()+5*60*1000)});
for (const [id,patch] of Object.entries({
  'creation-cannot-forge-assistant-roster':{assistantUids:['linked','creator','outsider']},
  'creation-cannot-preclaim-scheduled-request':{claimedBy:'linked',status:'scheduled',scheduledAt:future},
  'creation-cannot-forge-pending-acceptance':{pendingAcceptance:freshAcceptance()},
  'creation-cannot-forge-acceptance-queue':{queuedAcceptances:[{assistantUid:'outsider',assistantName:'outsider',acceptedAt:stamp}]},
  'create.missing-assistant':{assistantUids:['linked']},'create.target':{targetAssistantUid:'outsider'},
  'create.preclaim':{scheduledAt:future,claimedBy:'linked'},'create.session':{sessionId:'existing'},
  'create.schedule':{scheduledAt:'soon'},'create.availability':{availableUntil:null},
  'create.recurrence':{isRecurring:1},'create.days':{recurringDays:'weekly'},
  'create.weekday':{recurringDays:['4']},'create.segments':{segments:{}},
  'create.negative':{totalPages:-1},'create.fraction':{totalPages:1.5},
  'create.refresh':{needsPlanRefresh:'yes'},'create.source':{recurrenceSourceRequestId:'previous'},
})) deny('normal-request.'+id,'normal-requests',()=>submitRequest(patch));
deny('normal-request.create.clock','normal-requests',()=>submitRequest({createdAt:stamp},[]));
deny('normal-request.create.no-clock','normal-requests',()=>submitRequest({},[]));
allow('normal-request.cancel','normal-requests',()=>changeRequest('student',{status:'cancelled'},['cancelledAt']));
deny('normal-request.claim','normal-requests',()=>update(requestPath,'linked',{claimedBy:'linked',status:'claimed'}));
const acceptSchedule = (uid='linked',extra={}) => changeRequest(uid,{...scheduleClaim,claimedBy:uid,...extra});
requestCase(allow,'schedule.accept',()=>acceptSchedule(),scheduled);
requestCase(allow,'schedule.broadcast',()=>acceptSchedule(),{...scheduled,targetAssistantUid:null});
requestCase(deny,'schedule.detached',()=>acceptSchedule(),scheduled,{'users/student':{assistants:['creator']}});
requestCase(deny,'schedule.unlisted',()=>acceptSchedule(),{...scheduled,targetAssistantUid:null,assistantUids:['creator']});
requestCase(deny,'schedule.wrong-target',()=>acceptSchedule('creator'),scheduled);
requestCase(deny,'schedule.student',()=>acceptSchedule('student'),scheduled);
requestCase(deny,'schedule.immediate',()=>acceptSchedule(),requestCreate);
requestCase(deny,'schedule.pending',()=>changeRequest('linked',{pendingAcceptance:freshAcceptance()}),scheduled);
requestCase(deny,'schedule.replace-pending',()=>acceptSchedule(),{...scheduled,pendingAcceptance:freshAcceptance()});
requestCase(deny,'schedule.accept-twice',()=>acceptSchedule('creator'),{...renewal,targetAssistantUid:null});
for (const [field,value] of Object.entries({claimedBy:'creator',assistantName:1,studentUid:'creator',
  assistantUids:['linked'],targetAssistantUid:null,scheduledAt:farFuture,createdAt:future,
  isRecurring:true,recurringDays:[2],segments:[],sessionId:'fake',planId:'other'})) {
  requestCase(deny,'schedule.forge-'+field,()=>acceptSchedule('linked',{[field]:value}),scheduled);
}
const immediatePlan = {...requestCreate,createdAt:stamp,needsPlanRefresh:true,pendingAcceptance:freshAcceptance()};
for (const [id,data] of Object.entries({immediate:immediatePlan,scheduled,renewal,
  recurring:{...requestCreate,isRecurring:true},retry:{...renewal,...refresh,planRefreshedAt:stamp}})) {
  requestCase(allow,'refresh.'+id,()=>refreshRequest(),data);
}
requestCase(deny,'refresh.ineligible',()=>refreshRequest(),requestCreate);
requestCase(deny,'refresh.assistant',()=>refreshRequest({},'linked'),renewal);
requestCase(deny,'refresh.clock',()=>changeRequest('student',{...refresh,planRefreshedAt:stamp}),renewal);
requestCase(deny,'refresh.no-clock',()=>changeRequest('student',refresh),renewal);
for (const [field,value] of Object.entries({segments:'bad',totalPages:-1,needsPlanRefresh:true,planId:'other',
  planType:'review',planSelectionMode:'scheduled',competitionId:'c',sessionType:'review',scheduledAt:farFuture,
  availableUntil:future,isRecurring:false,recurringDays:[3],recurrenceSourceRequestId:'other',claimedBy:'creator',
  assistantUids:['creator'],targetAssistantUid:null,status:'open',studentName:'other'})) {
  requestCase(deny,'refresh.forge-'+field,()=>refreshRequest({[field]:value}),renewal);
}
const cancelRequest = (uid='student',extra={}) => changeRequest(uid,{status:'cancelled',...extra});
requestCase(allow,'cancel.renewal',()=>cancelRequest(),renewal);
requestCase(allow,'cancel.pending',()=>cancelRequest(),immediatePlan);
requestCase(allow,'cancel.malformed',()=>cancelRequest(),{...scheduled,status:'scheduled',claimedBy:1,
  targetAssistantUid:{},assistantUids:'bad',scheduledAt:'bad',segments:null});
requestCase(deny,'cancel.assistant',()=>cancelRequest('linked'),renewal);
requestCase(deny,'cancel.clock',()=>cancelRequest('student',{cancelledAt:stamp}),scheduled);
requestCase(deny,'cancel.clear-pending',()=>cancelRequest('student',{pendingAcceptance:null}),immediatePlan);
requestCase(deny,'cancel.session',()=>cancelRequest(),{...scheduled,sessionId:'existing'});
for (const status of ['expired','rejected','claimed']) {
  requestCase(deny,'direct.'+status,()=>changeRequest('student',{status}),renewal);
}
for (const status of ['claimed','cancelled','expired','rejected','completed']) {
  const terminal = {...renewal,status,sessionId:status==='claimed'?'existing':null};
  requestCase(deny,status+'.reopen',()=>changeRequest('student',{status:'open'}),terminal);
  requestCase(deny,status+'.refresh',()=>refreshRequest(),terminal);
  requestCase(deny,status+'.cancel',()=>changeRequest('student',{status:'cancelled'},['cancelledAt']),terminal);
  requestCase(deny,status+'.delete',()=>remove(requestPath,'student'),terminal);
}
// Both transactions read the same open version. The losing commit must retry
// and observe either cancellation or a pending acceptance before replacing.
requestCase(allow,'replacement-races-acceptance',async()=>{
  const snapshot = await read(requestPath,'student');
  const {updateTime} = JSON.parse(snapshot.body);
  const commit = (uid,mutation) => batch(uid,[{...mutation,currentDocument:{updateTime}}]);
  const [replace,accept] = await Promise.all([
    commit('student',write(requestPath,{status:'cancelled'},true,['cancelledAt'])),
    commit('linked',write(requestPath,{pendingAcceptance:freshAcceptance()},true)),
  ]);
  const result = await read(requestPath,'student');
  const state = JSON.parse(result.body).fields;
  const cancelled = state.status.stringValue==='cancelled' && state.pendingAcceptance.nullValue===null;
  const accepted = state.status.stringValue==='open' &&
    state.pendingAcceptance.mapValue?.fields.assistantUid.stringValue==='linked';
  return (replace.status===200 && accept.status!==200 && cancelled) ||
    (accept.status===200 && replace.status!==200 && accepted)
    ? result : {status:500,body:JSON.stringify({replace,accept,state})};
},{...requestCreate,createdAt:stamp});
allow('normal-request.assistant-accepts','normal-requests',()=>update('recitationRequests/req','linked',{pendingAcceptance:freshAcceptance()}));
deny('normal-request.student-cannot-forge-acceptance','normal-requests',()=>update('recitationRequests/req','student',{pendingAcceptance:freshAcceptance()}));
deny('normal-request.assistant-cannot-accept-as-other','normal-requests',()=>update('recitationRequests/req','linked',{pendingAcceptance:{...freshAcceptance(),assistantUid:'outsider'}}));
const waiting = (assistantUid,acceptedAt=stamp) => ({assistantUid,assistantName:assistantUid,acceptedAt});
const promote = entry => ({...entry,expiresAt:new Date(Date.now()+300000)});
const roster = ['linked','creator','a2','a3','a4','a5','a6'];
const waiters = roster.slice(1).map(uid=>waiting(uid));
const [first,second,third,fourth,fifth] = waiters;
const queueState = (entries=[],extra={}) => ({
  ...requestCreate,createdAt:new Date(),assistantUids:roster,targetAssistantUid:null,
  pendingAcceptance:promote(waiting('linked')),queuedAcceptances:entries,...extra,
});
const queueCase = (expect,id,uid,patch,state,assistants=roster) =>
  requestCase(expect,id,()=>changeRequest(uid,patch()),state,{'users/student':{role:'student',assistants}});
const append = (entries,uid,extra={}) => () => ({
  queuedAcceptances:[...entries,{...waiting(uid,new Date()),...extra}],
});
const release = (head,tail=[],extra={}) => () => ({
  pendingAcceptance:head?{...promote(head),...extra}:null,queuedAcceptances:tail,
});
const emptyRequest = queueState([],{pendingAcceptance:null});
requestCase(allow,'transformed-acceptance',()=>changeRequest('linked',{
  pendingAcceptance:{assistantUid:'linked',assistantName:'linked',expiresAt:new Date(Date.now()+300000)},
},['pendingAcceptance.acceptedAt']),emptyRequest);
for(const [id,extra] of Object.entries({
  'past-acceptance':{acceptedAt:stamp},'future-acceptance':{acceptedAt:future},
  'long-deadline':{expiresAt:future},'extra-key':{role:'admin'},'missing-name':{assistantName:null},
})) queueCase(deny,id,'linked',()=>({pendingAcceptance:{...freshAcceptance(),...extra}}),emptyRequest);
for(const seconds of [150,450]) {
  queueCase(deny,'outside-deadline-'+seconds,'linked',()=>({
    pendingAcceptance:{...freshAcceptance(),expiresAt:new Date(Date.now()+seconds*1000)},
  }),emptyRequest);
}
for(const skew of [-90,90]) {
  queueCase(allow,'clock-skew-'+skew,'linked',()=>({
    pendingAcceptance:{...freshAcceptance(),acceptedAt:new Date(Date.now()+skew*1000),expiresAt:new Date(Date.now()+(300+skew)*1000)},
  }),emptyRequest);
}
queueCase(deny,'availability-ended','linked',()=>({pendingAcceptance:freshAcceptance()}),
  {...emptyRequest,availableUntil:stamp});
queueCase(deny,'removed-claim','linked',()=>({pendingAcceptance:freshAcceptance()}),emptyRequest,['creator']);
queueCase(deny,'wrong-target-claim','creator',()=>({pendingAcceptance:promote(waiting('creator',new Date()))}),
  {...emptyRequest,targetAssistantUid:'linked'});
queueCase(allow,'assistant-queues','creator',append([],'creator'),queueState());
queueCase(allow,'fifth-waiter','a5',append(waiters.slice(0,4),'a5'),queueState(waiters.slice(0,4)));
queueCase(deny,'sixth-waiter','a6',append(waiters.slice(0,5),'a6'),queueState(waiters.slice(0,5)));
queueCase(deny,'pending-rejoins','linked',append([],'linked'),queueState());
queueCase(deny,'duplicate-new-name','creator',append([first],'creator',{assistantName:'changed'}),queueState([first]));
queueCase(deny,'legacy-duplicate-append','a3',append([first,first],'a3'),queueState([first,first]));
queueCase(deny,'fifth-repeats-first','creator',append(waiters.slice(0,4),'creator'),queueState(waiters.slice(0,4)));
queueCase(deny,'reordered-append','a3',append([second,first],'a3'),queueState([first,second]));
queueCase(deny,'forged-queue-time','creator',append([],'creator',{acceptedAt:stamp}),queueState());
queueCase(deny,'extra-queue-key','creator',append([],'creator',{expiresAt:future}),queueState());
queueCase(deny,'removed-waiter','creator',append([],'creator'),queueState(),['linked']);
queueCase(deny,'targeted-queue','creator',append([],'creator'),queueState([],{targetAssistantUid:'linked'}));
const expiredQueue = queueState([],{pendingAcceptance:{...waiting('linked'),expiresAt:stamp}});
queueCase(deny,'expired-append','creator',append([],'creator'),expiredQueue);
queueCase(deny,'expired-release','student',release(null),expiredQueue);
queueCase(allow,'student-rejects-current-and-promotes-next','student',release(first),queueState([first]));
queueCase(allow,'pending-withdraws','linked',release(null),queueState());
queueCase(deny,'waiter-withdraws-pending','creator',release(first),queueState([first]));
queueCase(allow,'full-fifo','linked',release(first,[second,third,fourth,fifth]),queueState(waiters.slice(0,5)));
queueCase(deny,'oversized-release','student',release(first,waiters.slice(1)),queueState(waiters));
const legacyQueue = queueState([waiting('linked'),first,second,{...first,assistantName:'duplicate'},third]);
queueCase(allow,'legacy-fifo','student',release(first,[second,third]),legacyQueue);
queueCase(deny,'skip-head','student',release(second,[first,third]),legacyQueue);
queueCase(deny,'reorder-tail','student',release(first,[third,second]),legacyQueue);
queueCase(deny,'replace-tail','student',release(first,[second,second]),queueState([first,second,third]));
queueCase(deny,'drop-tail','student',release(first),queueState([first,second]));
queueCase(deny,'reset-accepted-at','student',release(first,[],{acceptedAt:future}),queueState([first]));
queueCase(deny,'extend-promotion','student',release(first,[],{expiresAt:future}),queueState([first]));
queueCase(allow,'skip-removed','student',release(second),queueState([first,second,third]),['linked','a2']);
queueCase(deny,'promote-removed','student',release(first,[second]),queueState([first,second]),['linked','a2']);
queueCase(allow,'clear-ineligible','student',release(null),queueState([first],{targetAssistantUid:'linked'}));
requestCase(allow,'concurrent-claims',async()=>{
  const {updateTime}=JSON.parse((await read(requestPath,'student')).body);
  const actors=['linked','creator'];
  const results=await Promise.all(actors.map(uid=>batch(uid,[{
    ...write(requestPath,{pendingAcceptance:promote(waiting(uid,new Date()))},true),
    currentDocument:{updateTime},
  }])));
  const state=await read(requestPath,'student');
  const winner=JSON.parse(state.body).fields.pendingAcceptance.mapValue?.fields.assistantUid.stringValue;
  const index=actors.indexOf(winner);
  if(index<0 || results[index].status!==200 || results[1-index].status===200)
    return {status:500,body:JSON.stringify(results)};
  const loser=actors[1-index];
  return changeRequest(loser,append([],loser)());
},emptyRequest);
deny('normal-request.student-cannot-forge-queued-promotion','normal-requests',()=>update('recitationRequests/req','student',{
  pendingAcceptance:{assistantUid:'outsider',assistantName:'outsider',acceptedAt:stamp,expiresAt:future},queuedAcceptances:[],
}),{'recitationRequests/req':{
  studentUid:'student',assistantUids:['linked','creator'],claimedBy:null,status:'open',
  pendingAcceptance:{assistantUid:'linked',assistantName:'linked',acceptedAt:stamp,expiresAt:future},
  queuedAcceptances:[{assistantUid:'creator',assistantName:'creator',acceptedAt:stamp}],
}});
deny('normal-request.outsider-cancel','normal-requests',()=>update('recitationRequests/req','outsider',{status:'cancelled'}));
deny('normal-request.hijack-claim','normal-requests',()=>update('recitationRequests/req','outsider',{claimedBy:'outsider',status:'claimed'}));
const acceptedStartRequest = (status='open') => ({
  ...(status==='open'?requestCreate:scheduled),
  studentUid:'student',assistantUids:['linked'],claimedBy:status==='scheduled_accepted'?'linked':null,
  status,targetAssistantUid:'linked',segments:[{partId:1,boardIds:[1]}],planId:'plan',
  planType:'memorization',planSelectionMode:'none',
  pendingAcceptance:status==='open'?freshAcceptance():null,
});
const acceptedStartWrites = (sessionExtra={},claimExtra={}) => {
  const sessionData={
    studentUid:'student',assistantUid:'linked',status:'active',boardDocId:null,partId:1,
    assistantResponse:'accepted',totalMistakes:0,criticalMistakes:0,
    segments:[{partId:1,boardIds:[1]}],planId:'plan',planType:'memorization',
    planSelectionMode:'none',requestId:'accepted-start',...sessionExtra,
  };
  return [
    write('sessions/new-session',sessionData,false,['requestedAt','startedAt']),
    write('recitationRequests/accepted-start',{
      status:'claimed',claimedBy:'linked',sessionId:'new-session',pendingAcceptance:null,...claimExtra,
    },true),
  ];
};
allow('normal-request.student-starts-immediate-accepted','normal-sessions',()=>batch('student',acceptedStartWrites()),{
  'recitationRequests/accepted-start':acceptedStartRequest('open'),
});
deny('normal-request.start-after-availability','normal-sessions',()=>batch('student',acceptedStartWrites()),{
  'recitationRequests/accepted-start':{...acceptedStartRequest(),availableUntil:stamp},
});
const startPath = 'recitationRequests/accepted-start';
// Compute the appointment at fixture reset so suite runtime cannot cross the threshold.
const appointment = minutes => ({
  get [startPath]() {
    return {...acceptedStartRequest('scheduled_accepted'),scheduledAt:new Date(Date.now()+minutes*60000)};
  },
});
const startBatch = () => batch('student',acceptedStartWrites());
allow('normal-request.student-starts-scheduled-accepted','normal-sessions',startBatch,appointment(4));
allow('normal-request.start-at-window-open','normal-sessions',startBatch,appointment(5));
deny('normal-request.start-before-window','normal-sessions',startBatch,appointment(10));
const missingTime = acceptedStartRequest('scheduled_accepted');
delete missingTime.scheduledAt;
for (const [id,data] of Object.entries({
  'missing-time':missingTime,
  'malformed-time':{...missingTime,scheduledAt:stamp.toISOString()},
  'null-time':{...missingTime,scheduledAt:null},
  'wrong-booking':{...missingTime,scheduledAt:stamp,assistantUids:['linked','creator'],claimedBy:'creator'},
  'open-with-schedule':{...acceptedStartRequest(),scheduledAt:stamp},
  'no-pending':{...acceptedStartRequest(),pendingAcceptance:null},
  'other-winner':{...acceptedStartRequest(),assistantUids:['linked','creator'],
    pendingAcceptance:{...freshAcceptance(),assistantUid:'creator'}},
  'other-target':{...acceptedStartRequest(),targetAssistantUid:'creator'},
  'already-bound':{...acceptedStartRequest(),sessionId:'old'},
})) {
  deny(`normal-request.start-${id}`,'normal-sessions',startBatch,{[startPath]:data});
}
deny('normal-request.start-detached','normal-sessions',startBatch,{
  [startPath]:acceptedStartRequest(),'users/student':{role:'student',assistants:[]},
});
deny('normal-request.start-over-existing-session','normal-sessions',startBatch,{
  [startPath]:acceptedStartRequest(),
  'sessions/new-session':{studentUid:'student',assistantUid:'linked',status:'pending'},
});
for (const [id,session,claim] of [
  ['request-id',{requestId:'different'},{}],
  ['segments',{segments:[]},{}],
  ['plan',{planId:'other'},{}],
  ['part',{partId:2},{}],
  ['recurrence',{recurringRenewed:true},{}],
  ['session-id',{},{sessionId:'different'}],
  ['assistant',{assistantUid:'creator'},{}],
  ['student',{studentUid:'outsider'},{}],
  ['extra-change',{},{totalPages:999}],
  ['retained-pending',{},{pendingAcceptance:freshAcceptance()}],
]) {
  deny(`normal-request.start-mismatch-${id}`,'normal-sessions',
    ()=>batch('student',acceptedStartWrites(session,claim)),{[startPath]:acceptedStartRequest()});
}
deny('normal-request.session-without-claim','normal-sessions',
  ()=>batch('student',[acceptedStartWrites()[0]]),appointment(4));
deny('normal-request.session-from-stale-claim','normal-sessions',
  ()=>batch('student',[acceptedStartWrites()[0]]),{
    [startPath]:{...acceptedStartRequest(),status:'claimed',claimedBy:'linked',
      sessionId:'new-session',pendingAcceptance:null},
  });
deny('normal-request.failed-start-rolls-back','normal-sessions',async()=>{
  const result=await batch('student',acceptedStartWrites({totalMistakes:1}));
  const session=await read('sessions/new-session','admin');
  const original=await read(startPath,'student');
  const data=JSON.parse(original.body).fields;
  if(session.status!==404 || data?.status?.stringValue!=='open' || data.sessionId ||
      data.pendingAcceptance?.mapValue?.fields?.assistantUid?.stringValue!=='linked') {
    throw Error('Failed start created a session or consumed the pending acceptance');
  }
  return result;
},{[startPath]:acceptedStartRequest()});
deny('normal-request.claim-without-session','normal-requests',()=>batch('student',[acceptedStartWrites()[1]]),{
  'recitationRequests/accepted-start':acceptedStartRequest('open'),
});
deny('normal-request.immediate-accepted-request-transition','normal-requests',()=>update('recitationRequests/accepted-start','student',{
  status:'claimed',claimedBy:'linked',sessionId:'new-session',pendingAcceptance:null,
}),{
  'recitationRequests/accepted-start':acceptedStartRequest('open'),
  'sessions/new-session':{
    studentUid:'student',assistantUid:'linked',status:'active',assistantResponse:'accepted',requestId:'accepted-start',
  },
});
deny('normal-request.outsider-starts-accepted-session','normal-sessions',()=>batch('outsider',acceptedStartWrites()),{
  'recitationRequests/accepted-start':acceptedStartRequest('open'),
});
deny('normal-request.student-starts-expired-acceptance','normal-sessions',()=>batch('student',acceptedStartWrites()),{
  'recitationRequests/accepted-start':{...acceptedStartRequest('open'),pendingAcceptance:{assistantUid:'linked',acceptedAt:stamp,expiresAt:stamp}},
});

// Notifications: list query must constrain recipient, not just the UI filter.
allow('notifications.recipient-read','notifications',()=>read('notifications/n','student'));
deny('notifications.sender-read','notifications',()=>read('notifications/n','linked'));
allow('notifications.owner-list','notifications',()=>query('notifications','student',[['recipientUid','EQUAL','student']]));
deny('notifications.unfiltered-list','notifications',()=>query('notifications','student'));
deny('notifications.sender-cleanup','notifications',()=>remove('notifications/n','linked'));
allow('notifications.owner-cleanup','notifications',()=>remove('notifications/n','student'));
allow('notifications.mark-read','notifications',()=>update('notifications/n','student',{status:'read'}));
deny('notifications.spoof-push','notifications',()=>create('notifications/spoof','outsider',{recipientUid:'student',senderUid:'admin',type:'competitionSessionRequest',title:'Forged',referenceId:'compReq:missing_missing'}));
deny('notifications.redirect','notifications',()=>update('notifications/n','student',{recipientUid:'outsider'}));
deny('notifications.anonymous-create','notifications',()=>create('notifications/new',null,{recipientUid:'student'}));
const appealStudent = {role:'student',fullName:'Student',isSuspended:true,warningCount:3};
const suspendedProfile = {'users/student':appealStudent};
const appealData = {studentUid:'student',studentName:'Student',reason:'Please review',status:'pending'};
const legacyAppeal = {...suspendedProfile,'appeals/a':{studentUid:'student',status:'pending'}};
const lockedAppeal = {...legacyAppeal,'appealLocks/student':{appealId:'a'}};
function submitAppealBatch(changes={},lock={appealId:'new'}) {
  const data = {...appealData,...changes};
  return batch('student',[
    write('appeals/new',data,false,'createdAt' in data ? [] : ['createdAt']),
    write('appealLocks/student',lock),
  ]);
}
allow('appeals.owner-create','appeals',()=>submitAppealBatch(),suspendedProfile);
allow('appeals.device-time','appeals',()=>submitAppealBatch({createdAt:new Date(),reason:'x'.repeat(1000)}),suspendedProfile);
deny('appeals.no-lock','appeals',()=>batch('student',[write('appeals/new',appealData,false,['createdAt'])]),suspendedProfile);
for (const field of [...Object.keys(appealData),'createdAt']) {
  deny('appeals.missing-'+field,'appeals',()=>{
    const data = {...appealData,createdAt:new Date()};
    delete data[field];
    return batch('student',[write('appeals/new',data),write('appealLocks/student',{appealId:'new'})]);
  },suspendedProfile);
}
deny('appeals.forged-create','appeals',()=>submitAppealBatch({studentUid:'outsider'}),suspendedProfile);
deny('appeals.not-suspended','appeals',()=>submitAppealBatch(),{'users/student':{...appealStudent,isSuspended:false}});
allow('appeals.suspended-assistant','appeals',()=>submitAppealBatch(),{'users/student':{...appealStudent,role:'assistant'}});
for (const [name,changes] of Object.entries({
  status:{status:'approved'},name:{studentName:'Fake'},extra:{resolvedBy:'admin'},
  empty:{reason:''},blank:{reason:'   '},long:{reason:'x'.repeat(1001)},type:{reason:42},
  old:{createdAt:new Date(0)},future:{createdAt:future},timestamp:{createdAt:'today'},
})) deny('appeals.invalid-'+name,'appeals',()=>submitAppealBatch(changes),suspendedProfile);
deny('appeals.lock-only','appeals',()=>create('appealLocks/student','student',{appealId:'missing'}),suspendedProfile);
deny('appeals.lock-extra','appeals',()=>submitAppealBatch({}, {appealId:'new',extra:1}),suspendedProfile);
deny('appeals.lock-mismatch','appeals',()=>submitAppealBatch({}, {appealId:'a'}),legacyAppeal);
deny('appeals.lock-foreign-target','appeals',()=>create('appealLocks/student','student',{appealId:'a'}),
  {...suspendedProfile,'appeals/a':{studentUid:'outsider',status:'pending'}});
deny('appeals.lock-resolved-target','appeals',()=>create('appealLocks/student','student',{appealId:'a'}),
  {...suspendedProfile,'appeals/a':{studentUid:'student',status:'rejected'}});
allow('appeals.lock-legacy','appeals',()=>create('appealLocks/student','student',{appealId:'a'}),legacyAppeal);
for (const actor of ['admin','outsider']) {
  deny('appeals.lock-write-'+actor,'appeals',()=>create('appealLocks/student',actor,{appealId:'a'}),legacyAppeal);
}
deny('appeals.second-pending','appeals',()=>submitAppealBatch(),lockedAppeal);
for (const status of ['approved','rejected']) {
  const decided = {...lockedAppeal,'appeals/a':{studentUid:'student',status}};
  allow('appeals.new-after-'+status,'appeals',()=>submitAppealBatch(),decided);
  deny('appeals.approve-after-'+status,'appeals',()=>batch('admin',[appealDecision()]),decided);
}
for (const [name,path] of [['','appeals/a'],['lock-','appealLocks/student']]) {
  allow('appeals.'+name+'owner-read','appeals',()=>read(path,'student'),lockedAppeal);
  allow('appeals.'+name+'admin-read','appeals',()=>read(path,'admin'),lockedAppeal);
  deny('appeals.'+name+'outsider-read','appeals',()=>read(path,'outsider'),lockedAppeal);
  for (const actor of ['student','admin']) {
    deny('appeals.'+name+'delete-'+actor,'appeals',()=>remove(path,actor),lockedAppeal);
  }
}
allow('appeals.pending-owner-query','appeals',()=>query('appeals','student',
  [['studentUid','EQUAL','student'],['status','EQUAL','pending']]),legacyAppeal);
const appealInbox = actor => request(`/v1/${db}:runQuery`,actor,'POST',{structuredQuery:{
  from:[{collectionId:'appeals'}],
  where:{fieldFilter:{field:{fieldPath:'status'},op:'EQUAL',value:encode('pending')}},
  orderBy:[{field:{fieldPath:'createdAt'},direction:'ASCENDING'}],limit:50,
}});
allow('appeals.admin-inbox','appeals',()=>appealInbox('admin'),{'appeals/a':{...appealData,createdAt:stamp}});
deny('appeals.student-inbox','appeals',()=>appealInbox('student'),legacyAppeal);
function appealDecision(changes={}) {
  return write('appeals/a',{status:'approved',resolvedBy:'admin',...changes},true,['resolvedAt']);
}
deny('appeals.owner-resolve','appeals',()=>batch('student',[appealDecision({resolvedBy:'student'})]),legacyAppeal);
allow('appeals.admin-resolve-batch','appeals',()=>batch('admin',[
  appealDecision(),write('users/student',{isSuspended:false,warningCount:0},true),
]),legacyAppeal);
allow('appeals.reject-legacy','appeals',()=>batch('admin',[appealDecision({status:'rejected'})]),legacyAppeal);
deny('appeals.missing-resolver','appeals',()=>batch('admin',[
  write('appeals/a',{status:'approved'},true,['resolvedAt']),
]),legacyAppeal);
deny('appeals.missing-resolution-time','appeals',()=>update('appeals/a','admin',{
  status:'approved',resolvedBy:'admin',
}),legacyAppeal);
deny('appeals.client-resolution-time','appeals',()=>update('appeals/a','admin',{
  status:'approved',resolvedBy:'admin',resolvedAt:new Date(0),
}),legacyAppeal);
for (const [name,changes] of Object.entries({
  reason:{reason:'changed'},owner:{studentUid:'outsider'},resolver:{resolvedBy:'outsider'},
  status:{status:'cancelled'},pending:{status:'pending'},
})) deny('appeals.decision-'+name,'appeals',()=>batch('admin',[appealDecision(changes)]),
  {'appeals/a':{...appealData,createdAt:stamp}});

// Competition creation, actual multi-document batches, membership, ranks, cycles.
deny('competition.legacy-private-related-create','competition-create',()=>create('competitions/new','linked',comp({creatorId:'linked',participants:['linked','student'],participantsCount:2})),{'users/linked':{role:'student',assistants:['creator'],students:['student'],name:'linked'}});
deny('competition.legacy-private-self-only-create','competition-create',()=>create('competitions/new','linked',comp({creatorId:'linked',participants:['linked'],participantsCount:1})),{'users/linked':{role:'student',assistants:['creator'],students:['student'],name:'linked'}});
deny('competition.legacy-private-admin-create','competition-create',()=>create('competitions/new','admin',comp({creatorId:'admin',creatorRole:'admin',participants:['admin'],participantsCount:1})));
const privateCompetitionReceipt = 'users/linked/privateCompetitionRequests/stable-request-identifier';
deny('competition.private-receipt-create-client','competition-create',()=>create(
  privateCompetitionReceipt,'linked',{competitionId:'forged',excludedCount:0},
));
deny('competition.private-receipt-read-client','competition-create',()=>read(privateCompetitionReceipt,'linked'),{
  [privateCompetitionReceipt]:{competitionId:'approved',excludedCount:0},
});
allow('competition.admin-global-create','competition-create',()=>create('competitions/new','admin',comp({creatorId:'admin',creatorRole:'admin',isGlobal:true,participants:['admin'],participantsCount:1})));
allow('competition.weekly-friday-local-solar-create','competition-create',()=>create('competitions/weekly-friday','admin',comp({
  creatorId:'admin',creatorRole:'admin',type:'recitation',isGlobal:true,
  participants:['admin'],participantsCount:1,autoExtend:true,
  recurrenceType:'weekly_friday',recurrenceTimeZone:'local_solar',
})));
deny('competition.generic-autoextend-create','competition-create',()=>create('competitions/generic-autoextend','admin',comp({
  creatorId:'admin',creatorRole:'admin',isGlobal:true,
  participants:['admin'],participantsCount:1,autoExtend:true,
})));
deny('competition.student-global-create','competition-create',()=>create('competitions/new','student',comp({creatorId:'student',isGlobal:true})));
deny('competition.tadabbur-client-create-admin','competition-create',()=>create('competitions/tadabbur-new','admin',comp({creatorId:'admin',creatorRole:'admin',type:'tadabbur',isGlobal:true,participants:['admin'],participantsCount:1})));
deny('competition.tadabbur-client-create-assistant','competition-create',()=>create('competitions/tadabbur-new','linked',comp({creatorId:'linked',type:'tadabbur',isGlobal:false,participants:['linked','student'],participantsCount:2})),{'users/linked':{role:'student',assistants:['creator'],students:['student'],name:'linked'}});
deny('competition.tadabbur-admin-activate-client','competition-admin',()=>update('competitions/tadabbur-preparing','admin',{status:'active',manifestState:'ready'}));
deny('competition.tadabbur-creator-mutates-manifest-metadata','competition-admin',()=>update('competitions/tadabbur','admin',{manifestHash:'forged'}));
deny('competition.tadabbur-creator-delete','competition-admin',()=>remove('competitions/tadabbur','admin'));
const tadabburFullRoster=Array.from({length:400},(_,i)=>`td-member-${i}`);
function hifzRosterBoundary(size) {
  const participants = Array.from({length:size},(_,i)=>`hifz-member-${i}`);
  return {
    fixtures: {'competitions/hifz-cap': comp({isGlobal:true,participants,participantsCount:size})},
    join: () => batch('outsider',[
      write('competitions/hifz-cap',{participants:[...participants,'outsider'],participantsCount:size+1},true),
      initialProgressWrite('competitions/hifz-cap/progress/outsider','outsider',size+1),
    ]),
  };
}
const hifz399 = hifzRosterBoundary(399);
const hifz400 = hifzRosterBoundary(400);
allow('competition.hifz-join-to-400','competition-membership',hifz399.join,hifz399.fixtures);
deny('competition.hifz-join-over-400','competition-membership',hifz400.join,hifz400.fixtures);
deny('competition.admin-roster-growth-over-400','competition-membership',
  ()=>update('competitions/hifz-cap','admin',{
    participants:[...hifz400.fixtures['competitions/hifz-cap'].participants,'outsider'],participantsCount:401,
  }),hifz400.fixtures);
deny('competition.tadabbur-join-over-bounded-roster','competition-membership',()=>batch('outsider',[
  write('competitions/tadabbur-full',{participants:[...tadabburFullRoster,'outsider'],participantsCount:401},true),
  initialProgressWrite('competitions/tadabbur-full/progress/outsider','outsider',401,'td-full'),
]),{'competitions/tadabbur-full':comp({
  creatorId:'admin',creatorRole:'admin',type:'tadabbur',isGlobal:true,
  participants:tadabburFullRoster,participantsCount:400,cycleId:'td-full',manifestState:'ready',
})});
deny('competition.fake-assistant-create','competition-create',()=>create('competitions/new','outsider',comp({creatorId:'outsider',participants:['outsider'],participantsCount:1})));
deny('competition.legacy-private-create-batch','competition-create',()=>batch('linked',[
  write('competitions/new',comp({creatorId:'linked',participants:['linked','student'],participantsCount:2})),
  write('competitions/new/progress/linked',{studentId:'linked',completedPages:[],progressPercent:0,rank:1,cycleId:'cycle-1'}),
  write('competitions/new/progress/student',{studentId:'student',completedPages:[],progressPercent:0,rank:2,cycleId:'cycle-1'}),
]));
allow('competition.admin-create-batch','competition-create',()=>batch('admin',[
  write('competitions/new',comp({creatorId:'admin',creatorRole:'admin',isGlobal:true,participants:['admin'],participantsCount:1})),
  initialProgressWrite('competitions/new/progress/admin','admin',1),
]));
const manyStudents=Array.from({length:100},(_,i)=>`linked-student-${i}`);
deny('competition.legacy-private-many-students-batch','competition-create',async()=>{
  const competition = comp({creatorId:'linked',participants:['linked',...manyStudents],participantsCount:manyStudents.length+1});
  const result = await batch('linked',[
    write('competitions/new',competition),
    ...['linked',...manyStudents].map((u,i)=>write(`competitions/new/progress/${u}`,{studentId:u,completedPages:[],progressPercent:0,rank:i+1,cycleId:'cycle-1'})),
  ]);
  const [root, progress] = await Promise.all([
    read('competitions/new','admin'), query('competitions/new/progress','admin'),
  ]);
  if (root.status !== 404 || progress.status !== 200 || JSON.parse(progress.body).some((entry)=>entry.document)) {
    throw Error('Denied competition seeded partial data');
  }
  if (result.status !== 500) return result;
  const message = JSON.parse(result.body).error?.message;
  if (message !== 'RST_STREAM closed stream. HTTP/2 error code: PROTOCOL_ERROR') return result;
  // For a 101-write denial the local emulator sends one rule explanation per
  // write, exceeding its gRPC header limit. Confirm the same root is explicitly
  // denied and report the original batch transport status alongside it.
  const rootDenial = await create('competitions/new','linked',competition);
  return {...rootDenial,evidence:{legacyBatchStatus:result.status,rootAbsent:true,progressEmpty:true}};
},{'users/linked':{role:'student',assistants:['creator'],students:manyStudents,name:'linked'},...Object.fromEntries(manyStudents.map(u=>[`users/${u}`,{role:'student',assistants:['linked'],students:[]}]))});
allow('competition.join-batch','competition-membership',()=>batch('outsider',[
  write('competitions/c',{participants:['creator','student','peer','other-peer','outsider'],participantsCount:5},true),
  initialProgressWrite('competitions/c/progress/outsider','outsider',5),
]),{'competitions/c':comp({creatorId:'admin',isGlobal:true,participants:['creator','student','peer','other-peer'],participantsCount:4})});
deny('competition.join-during-renewal','competition-membership',()=>batch('outsider',[
  write('competitions/c',{participants:['creator','student','peer','other-peer','outsider'],participantsCount:5},true),
  initialProgressWrite('competitions/c/progress/outsider','outsider',5),
]),{'competitions/c':comp({creatorId:'admin',isGlobal:true,participants:['creator','student','peer','other-peer'],participantsCount:4,renewalState:{phase:'progress'}})});
deny('competition.join-replace-roster','competition-membership',()=>update('competitions/c','outsider',{participants:['outsider'],participantsCount:999}));
allow('competition.creator-update','competition-admin',()=>update('competitions/c','creator',{title:'changed'}));
deny('competition.outsider-update','competition-admin',()=>update('competitions/c','outsider',{title:'changed'}));
allow('competition.creator-delete','competition-admin',()=>remove('competitions/c','creator'));
deny('competition.outsider-delete','competition-admin',()=>remove('competitions/c','outsider'));
deny('competition.list','competition-queries',()=>query('competitions','student'));
const competitionCatalog = (uid, filters) =>
  limitedQuery('competitions',uid,filters,50,'endDate','DESCENDING');
allow('competition.catalog-global-query','competition-queries',()=>competitionCatalog('outsider',[['isGlobal','EQUAL',true]]));
allow('competition.catalog-self-creator-query','competition-queries',()=>competitionCatalog('creator',[['creatorId','IN',['creator']]]));
allow('competition.catalog-self-and-assistants-query','competition-queries',()=>competitionCatalog('student',[['creatorId','IN',['student','creator','linked']]]),{
  'users/student':{role:'student',assistants:['creator','linked'],students:[]},
});
deny('competition.catalog-unrelated-creator-query','competition-queries',()=>competitionCatalog('student',[['creatorId','IN',['student','outsider']]]));
// G-05: sparse legacy profiles (no `assistants` field) keep their own access paths.
const sparseProfile = u => ({[`users/${u}`]:{role:'student',name:u}});
allow('competition.sparse-designated-verifier-get','competition-queries',()=>read('competitions/designated','linked'),sparseProfile('linked'));
allow('competition.sparse-self-creator-query','competition-queries',()=>competitionCatalog('creator',[['creatorId','IN',['creator']]]),sparseProfile('creator'));
allow('competition.sparse-creator-get','competition-queries',()=>read('competitions/c','creator'),sparseProfile('creator'));
allow('competition.sparse-participant-get','competition-queries',()=>read('competitions/c','student'),sparseProfile('student'));
deny('competition.sparse-unrelated-reader-get','competition-queries',()=>read('competitions/c','outsider'),sparseProfile('outsider'));
deny('competition.sparse-unrelated-creator-query','competition-queries',()=>competitionCatalog('outsider',[['creatorId','IN',['outsider','creator']]]),sparseProfile('outsider'));
allow('competition.catalog-admin-query','competition-queries',()=>competitionCatalog('admin',[]));
allow('competition.memberships-query','competition-queries',()=>query('competitions','student',[['participants','ARRAY_CONTAINS','student']]));
allow('competition.active-memberships-query','competition-queries',()=>limitedQuery('competitions','student',[
  ['participants','ARRAY_CONTAINS','student'],['endDate','GREATER_THAN_OR_EQUAL',stamp],
],50,'endDate'));
const historyQuery = (uid, filters) => limitedQuery('competitions',uid,[
  ...filters,['endDate','LESS_THAN',future],
],21,'endDate','DESCENDING');
allow('competition.history-member-query','competition-queries',()=>historyQuery('student',[['participants','ARRAY_CONTAINS','student']]));
allow('competition.history-global-query','competition-queries',()=>historyQuery('outsider',[['isGlobal','EQUAL',true]]));
allow('competition.history-creator-query','competition-queries',()=>historyQuery('student',[['creatorId','IN',['student','creator']]]),{
  'users/student':{role:'student',assistants:['creator'],students:[]},
});
allow('competition.history-admin-query','competition-queries',()=>historyQuery('admin',[]));
deny('competition.history-unscoped-query','competition-queries',()=>historyQuery('student',[]));
deny('competition.other-memberships-query','competition-queries',()=>query('competitions','outsider',[['participants','ARRAY_CONTAINS','student']]));
deny('competition.private-outsider-get','competition-queries',()=>read('competitions/c','outsider'));
allow('competition.private-designated-verifier-get','competition-queries',()=>read('competitions/designated','linked'));
allow('competition.private-invitee-get','competition-queries',()=>read('competitions/c','outsider'),{
  'competitions/c/invitations/outsider':{invitedUid:'outsider',status:'pending'},
});
deny('competition.invite-does-not-grant-list','competition-queries',()=>competitionCatalog('outsider',[['creatorId','IN',['creator']]]),{
  'competitions/c/invitations/outsider':{invitedUid:'outsider',status:'pending'},
});
allow('competition.linked-students-query','relationships',()=>query('users','linked',[['assistants','ARRAY_CONTAINS','linked']]));
allow('competition.leaderboard-query','competition-queries',()=>query('competitions/c/progress','student'));
deny('competition.session-query','competition-queries',()=>query('competitions/c/sessions','linked',[['status','EQUAL','pending']]),{
  'users/linked':{role:'student',assistants:[],students:['student']},
});
const currentSessions = [['status','IN',['pending','active']]];
allow('competition.session-details-member-query','competition-queries',()=>query('competitions/c/sessions','student',currentSessions));
allow('competition.session-details-peer-query','competition-queries',()=>query('competitions/c/sessions','peer',currentSessions));
deny('competition.session-details-outsider-query','competition-queries',()=>query('competitions/c/sessions','outsider',currentSessions));
allow('competition.session-details-global-outsider-query','competition-queries',()=>query('competitions/c/sessions','outsider',currentSessions),{
  'competitions/c':comp({isGlobal:true}),
});
allow('competition.session-details-creator-query','competition-queries',()=>query('competitions/c/sessions','creator',currentSessions));
allow('competition.session-details-admin-query','competition-queries',()=>query('competitions/c/sessions','admin',currentSessions));
allow('competition.sessions-own-student-query','competition-queries',()=>query('competitions/c/sessions','student',[['studentId','EQUAL','student'],...currentSessions]));
allow('competition.sessions-own-verifier-query','competition-queries',()=>query('competitions/c/sessions','linked',[['verifierId','EQUAL','linked'],...currentSessions]));
allow('competition.session-assigned-verifier-get','competition-queries',()=>read('competitions/c/sessions/active','linked'));
allow('competition.session-student-get','competition-queries',()=>read('competitions/c/sessions/active','student'));
allow('competition.session-directed-assistant-get','competition-queries',()=>read('competitions/c/sessions/assistant','linked'));
allow('competition.session-directed-peer-get','competition-queries',()=>read('competitions/c/sessions/target-peer','peer'));
deny('competition.session-detached-assistant-get','competition-queries',()=>read('competitions/c/sessions/assistant','linked'),{
  'users/student':{role:'student',assistants:['creator'],students:[]},
  'users/linked':{role:'student',assistants:[],students:['student']},
});
// G-02: an untargeted "my assistants" request on a private competition the
// student's assistant cannot see. The assistant may open that one request only.
const g02Hidden = (extra={}) => ({
  'competitions/c':comp({defaultVerificationRoute:'assistants'}),
  'users/linked':{role:'student',assistants:[],students:['student']},
  'competitions/c/sessions/open-assistants':session({verificationRoute:'assistants'}),
  ...extra,
});
deny('competition.g02-hidden-competition-get','competition-queries',()=>read('competitions/c','linked'),g02Hidden());
allow('competition.g02-current-assistant-open-request-get','competition-queries',()=>read('competitions/c/sessions/open-assistants','linked'),g02Hidden());
allow('competition.g02-current-assistant-accepts-open-request','competition-accept',()=>update('competitions/c/sessions/open-assistants','linked',acceptance('linked',false)),g02Hidden());
deny('competition.g02-current-assistant-sessions-list','competition-queries',()=>query('competitions/c/sessions','linked',currentSessions),g02Hidden());
deny('competition.g02-current-assistant-sessions-list-unfiltered','competition-queries',()=>query('competitions/c/sessions','linked'),g02Hidden());
deny('competition.g02-current-assistant-other-session-get','competition-queries',()=>read('competitions/c/sessions/pending','linked'),g02Hidden({
  'competitions/c/sessions/pending':session({studentId:'peer',verificationRoute:'assistants'}),
}));
deny('competition.g02-current-assistant-history-get','competition-queries',()=>read('competitions/c/history/h','linked'),g02Hidden({
  'competitions/c/history/h':{winners:[]},
}));
deny('competition.g02-current-assistant-progress-get','competition-queries',()=>read('competitions/c/progress/student','linked'),g02Hidden());
deny('competition.g02-removed-assistant-get','competition-queries',()=>read('competitions/c/sessions/open-assistants','linked'),g02Hidden({
  'users/student':{role:'student',assistants:['creator'],students:[]},
}));
deny('competition.g02-non-assistant-get','competition-queries',()=>read('competitions/c/sessions/open-assistants','unlinked'),g02Hidden());
deny('competition.g02-targeted-other-assistant-get','competition-queries',()=>read('competitions/c/sessions/open-assistants','linked'),g02Hidden({
  'competitions/c/sessions/open-assistants':session({verificationRoute:'assistants',targetAssistantUid:'creator'}),
}));
deny('competition.g02-stray-peer-target-get','competition-queries',()=>read('competitions/c/sessions/open-assistants','linked'),g02Hidden({
  'competitions/c/sessions/open-assistants':session({verificationRoute:'assistants',targetPeerUid:'peer'}),
}));
for (const status of ['active','cancelled','completed']) {
  deny(`competition.g02-${status}-request-get`,'competition-queries',()=>read('competitions/c/sessions/open-assistants','linked'),g02Hidden({
    'competitions/c/sessions/open-assistants':session({verificationRoute:'assistants',status,verifierId:status==='cancelled'?'':'creator'}),
  }));
}
deny('competition.g02-peers-route-request-get','competition-queries',()=>read('competitions/c/sessions/open-assistants','linked'),g02Hidden({
  'competitions/c/sessions/open-assistants':session({verificationRoute:'peers'}),
}));
deny('competition.g02-legacy-request-get','competition-queries',()=>read('competitions/c/sessions/open-assistants','linked'),g02Hidden({
  'competitions/c/sessions/open-assistants':(()=>{const s=session();delete s.verificationRoute;return s;})(),
}));
deny('competition.g02-anonymous-get','competition-queries',()=>read('competitions/c/sessions/open-assistants',null),g02Hidden());
deny('competition.session-outsider-get','competition-queries',()=>read('competitions/c/sessions/active','outsider'));
deny('competition.progress-private-outsider-get','competition-queries',()=>read('competitions/c/progress/student','outsider'));
deny('competition.progress-private-outsider-query','competition-queries',()=>query('competitions/c/progress','outsider'));
allow('competition.progress-private-creators-student-query','competition-queries',()=>query('competitions/c/progress','linked'),{
  'users/linked':{role:'student',assistants:['creator'],students:[]},
});
allow('competition.progress-global-outsider-query','competition-queries',()=>orderedProgressQuery('outsider'),{
  'competitions/c':comp({isGlobal:true}),
});
allow('competition.invitations-invitee-get','competition-queries',()=>read('competitions/c/invitations/i','student'));
allow('competition.invitations-invitee-query','competition-queries',()=>query('competitions/c/invitations','student',[['invitedUid','EQUAL','student']]));
allow('competition.invitations-creator-query','competition-queries',()=>query('competitions/c/invitations','creator'));
allow('competition.invitations-admin-query','competition-queries',()=>query('competitions/c/invitations','admin'));
deny('competition.invitations-member-unfiltered-query','competition-queries',()=>query('competitions/c/invitations','student'));
deny('competition.invitations-outsider-get','competition-queries',()=>read('competitions/c/invitations/i','outsider'));
allow('plans.active-query','study-plans',()=>query('studyPlans','linked',[['studentUid','EQUAL','student'],['isActive','EQUAL',true]]));
allow('normal.session-query','normal-sessions',()=>query('sessions','linked',[['assistantUid','EQUAL','linked']]));
// E8. Check the same party listeners after the atomic start.
for (const uid of ['student','linked','admin']) {
  for (const path of [startPath,'sessions/new-session']) {
    allow(`regular.listener-${path.split('/')[0]}-${uid}`,'normal-sessions',async()=>{
      const started=await batch('student',acceptedStartWrites());
      if(started.status!==200) throw Error(started.body);
      return read(path,uid);
    },{[startPath]:acceptedStartRequest()});
  }
}
for (const uid of ['outsider','creator',null]) {
  deny(`regular.active-private-${uid}`,'normal-sessions',()=>read(regularPath,uid));
  requestCase(deny,`target-private-${uid}`,()=>read(requestPath,uid),requestCreate);
}
requestCase(allow,'target-get',()=>read(requestPath,'linked'),requestCreate);
requestCase(allow,'listed-get',()=>read(requestPath,'creator'),{...requestCreate,targetAssistantUid:null});
requestCase(deny,'unlisted-get',()=>read(requestPath,'creator'),acceptedStartRequest());
requestCase(deny,'former-get',()=>read(requestPath,'linked'),requestCreate,detachedRegular);
requestCase(allow,'claimed-detached-get',()=>read(requestPath,'linked'),renewal,detachedRegular);
for (const path of ['sessions','recitationRequests']) {
  deny(`regular.no-list-${path}`,'normal-sessions',()=>query(path,'linked'));
  deny(`regular.no-missing-probe-${path}`,'normal-sessions',()=>read(path+'/missing','linked'));
}
deny('normal-request.assistant-query','normal-requests',()=>query('recitationRequests','linked',[['assistantUids','ARRAY_CONTAINS','linked']]));
deny('normal-request.open-roster','normal-requests',()=>query('recitationRequests','linked',[
  ['assistantUids','ARRAY_CONTAINS','linked'],['status','EQUAL','open'],
]));
const historyFilters=[['studentUid','EQUAL','student'],['status','EQUAL','completed']];
for (const [uid,expect,fixture] of [
  ['student',allow,{}],['creator',allow,{}],['outsider',deny,{}],
  ['newassistant',deny,{'users/student':{role:'student',assistants:['linked']},
    'users/newassistant':{role:'student',students:['student']}}],
]) {
  for (const access of ['get','query']) {
    expect(`regular.history-${access}-${uid}`,'normal-sessions',async()=>{
      const finished=await finishRegular();
      if(finished.status!==200) throw Error(finished.body);
      const result=await (access==='get'?read(regularPath,uid):query('sessions',uid,historyFilters));
      if(access==='query' && result.status===200 &&
          !JSON.parse(result.body).some(row=>row.document?.name===`${db}/${regularPath}`)) {
        throw Error('Missing completed session from history');
      }
      return result;
    },fixture);
  }
}
deny('regular.history-without-status','normal-sessions',()=>query('sessions','creator',[historyFilters[0]]));
deny('regular.completed-global','normal-sessions',()=>query('sessions','linked',[historyFilters[1]]));
allow('regular.completed-admin','normal-sessions',()=>query('sessions','admin',[historyFilters[1]]));
allow('regular.legacy-active','normal-sessions',()=>query('sessions','linked',[
  historyFilters[0],['assistantUid','EQUAL','linked'],['status','EQUAL','active'],
]));

function regularQuery(collectionId,uid,conditions,order,limit) {
  const filter=([fieldPath,op,value])=>({fieldFilter:{field:{fieldPath},op,value:encode(value)}});
  const filters=conditions.map(condition=>condition.or
    ? {compositeFilter:{op:'OR',filters:condition.or.map(filter)}} : filter(condition));
  return request(`/v1/${db}:runQuery`,uid,'POST',{structuredQuery:{
    from:[{collectionId}],where:{compositeFilter:{op:'AND',filters}},
    ...(order?{orderBy:[{field:{fieldPath:order[0]},direction:order[1]}]}:{}),limit,
  }});
}
const openByStudent=[historyFilters[0],['status','EQUAL','open']];
allow('regular.replace-open','normal-requests',()=>query('recitationRequests','student',openByStudent));
allow('regular.find-open','normal-requests',()=>regularQuery('recitationRequests','student',openByStudent,null,1));
allow('regular.newest','normal-requests',()=>regularQuery('recitationRequests','student',openByStudent,['createdAt','DESCENDING'],10));
allow('regular.pending','normal-requests',()=>regularQuery('recitationRequests','student',[
  ...openByStudent,['pendingAcceptance.expiresAt','GREATER_THAN',new Date()],
],['pendingAcceptance.expiresAt','ASCENDING'],10),{[requestPath]:acceptedStartRequest()});
deny('regular.other-open','normal-requests',()=>query('recitationRequests','linked',openByStudent));
for(const [uid,expect] of [['linked',allow],['student',allow],['outsider',deny]]) {
  const actor=uid==='outsider'?'linked':uid;
  const parties=field=>({or:[['studentUid','EQUAL',actor],[field,'EQUAL',actor]]});
  expect('regular.social-'+uid,'normal-sessions',()=>regularQuery('sessions',uid,[
    ['status','EQUAL','active'],parties('assistantUid'),['startedAt','GREATER_THAN_OR_EQUAL',stamp],
  ],['startedAt','DESCENDING'],5));
  expect('regular.schedule-'+uid,'normal-requests',()=>regularQuery('recitationRequests',uid,[
    ['status','EQUAL','scheduled_accepted'],parties('claimedBy'),
    ['scheduledAt','GREATER_THAN_OR_EQUAL',stamp],['scheduledAt','LESS_THAN_OR_EQUAL',future],
  ],['scheduledAt','ASCENDING'],30),{[requestPath]:renewal});
}
allow('notifications.reference-recipient-query','notifications',()=>query('notifications','student',[['referenceId','EQUAL','req'],['recipientUid','EQUAL','student']]));
deny('notifications.reference-only-query','notifications',()=>query('notifications','linked',[['referenceId','EQUAL','req']]));
allow('relationships.pending-query','relationships',()=>query('studentRequests','linked',[['assistantUid','EQUAL','linked'],['status','EQUAL','pending']]));
const selfReadingWrite=(progressPercent=55,completedPages=Array.from({length:11},(_,i)=>i+1))=>batch('student',[
  write('competitions/recitation/progress/student',{
    completedPages,progressPercent,rankScore:55,completedCount:completedPages.length,
    cycleId:'cycle-1',
  },true,['rankTieAt','lastUpdated']),
]);
deny('competition.self-reading-float-rounding.client-write-denied','competition-progress',()=>selfReadingWrite(55.00000000000001));
deny('competition.self-reading-during-renewal','competition-progress',()=>selfReadingWrite(),{
  'competitions/recitation':comp({type:'recitation',endPage:20,renewalState:{phase:'progress'}}),
});
deny('competition.progress-create-during-renewal','competition-progress',()=>create(
  'competitions/c/progress/new-participant','student',
  {studentId:'student',completedPages:[],progressPercent:0,rankScore:0},
),{'competitions/c':comp({renewalState:{phase:'participants'}})});
deny('competition.self-reading-forged-percent','competition-progress',()=>selfReadingWrite(56));
deny('competition.self-reading-duplicate-pages','competition-progress',()=>selfReadingWrite(55,[1,2,3,4,5,6,7,8,9,10,10]));
deny('competition.self-hifz-progress','competition-progress',()=>update('competitions/c/progress/student','student',{completedPages:[1,2,3,4,5],progressPercent:100}));
deny('competition.assigned-assistant-progress','competition-progress',()=>update('competitions/c/progress/student','linked',{completedPages:[1],progressPercent:20}));
deny('competition.assigned-peer-progress','competition-progress',()=>update('competitions/c/progress/student','peer',{completedPages:[1],progressPercent:20}));
for(const u of ['outsider','role-assistant','role-verifier','other-peer']) deny(`competition.unassigned-progress-${u}`,'competition-progress',()=>update('competitions/c/progress/student',u,{completedPages:[5],progressPercent:100}));
// Assignment comes from the student's assistants link (the list the app shows).
// A creator's students mirror alone must not authorize progress seeding.
allow('competition.assistant-link-progress-create','competition-progress',()=>batch('creator',[
  initialProgressWrite('competitions/c/progress/new-linked','new-linked',5),
]),{'competitions/c':comp({participants:['creator','student','peer','other-peer','new-linked'],participantsCount:5}),'users/new-linked':{role:'student',assistants:['creator'],students:[],name:'new-linked'}});
deny('competition.mirror-only-progress-create','competition-progress',()=>batch('creator',[
  initialProgressWrite('competitions/c/progress/mirror-only','mirror-only',5),
]),{'competitions/c':comp({participants:['creator','student','peer','other-peer','mirror-only'],participantsCount:5}),'users/mirror-only':{role:'student',assistants:[],students:[],name:'mirror-only'},'users/creator':{role:'student',assistants:[],students:['mirror-only'],name:'creator'}});
const progressCreatePath = 'competitions/progress-create/progress/student';
const progressCreateFixture = {'competitions/progress-create':comp()};
for (const [name, change] of Object.entries({
  'cycle':{cycleId:'other-cycle'},
  'student':{studentId:'outsider'},
  'extra-key':{qualitySessionCount:0},
  'score':{rankScore:1},
})) {
  deny(`competition.progress-create-forged-${name}`,'competition-progress',()=>batch('student',[
    write(progressCreatePath,{...initialProgress('student',2),...change},false,['rankTieAt']),
  ]),progressCreateFixture);
}
deny('competition.progress-create-forged-tie-time','competition-progress',()=>create(
  progressCreatePath,'student',{...initialProgress('student',2),rankTieAt:stamp},
),progressCreateFixture);
const legacyProgressParent = comp();
delete legacyProgressParent.cycleId;
allow('competition.progress-create-legacy-cycle','competition-progress',()=>batch('student',[
  initialProgressWrite(progressCreatePath,'student',2,'progress-create'),
]),{'competitions/progress-create':legacyProgressParent});
deny('competition.progress-participant-self-delete','competition-progress',()=>remove('competitions/c/progress/student','student'));
allow('competition.progress-creator-delete','competition-progress',()=>remove('competitions/c/progress/student','creator'));
deny('competition.expired-progress-outsider','competition-progress',()=>remove('competitions/expired/progress/student','outsider'));
deny('competition.expired-session-outsider','competition-progress',()=>remove('competitions/expired/sessions/old','outsider'));
deny('competition.rank-peer-batch','competition-ranks',()=>batch('peer',[write('competitions/c/progress/student',{rank:2},true),write('competitions/c/progress/other-peer',{rank:1},true)]));
deny('competition.rank-linked-batch','competition-ranks',()=>batch('linked',[write('competitions/c/progress/student',{rank:2},true),write('competitions/c/progress/other-peer',{rank:1},true)]));
deny('competition.rank-outsider','competition-ranks',()=>update('competitions/c/progress/student','outsider',{rank:5}));
allow('competition.rank-query-uses-authoritative-score','competition-progress',()=>orderedProgressQuery('student'));
const rankBoundaryFixtures = {};
for (const count of [49, 50, 51]) {
  const competitionId = `rank-boundary-${count}`;
  const cycleId = `${competitionId}-cycle`;
  rankBoundaryFixtures[`competitions/${competitionId}`] = comp({cycleId, isGlobal:true, participants:Array.from({length:count},(_,i)=>`participant-${String(i).padStart(3,'0')}`)});
  for (let i = 0; i < count; i++) {
    const uid = `participant-${String(i).padStart(3,'0')}`;
    rankBoundaryFixtures[`competitions/${competitionId}/progress/${uid}`] = {
      studentId:uid, cycleId, rankScore:1, completedCount:1, rankTieAt:stamp,
      completedPages:[1], progressPercent:20,
    };
  }
}
allow('competition.rank-query-pages-49-50-51','competition-progress',async () => {
  for (const count of [49,50,51]) {
    const competitionId = `rank-boundary-${count}`;
    const first = await orderedProgressBoundaryQuery('student',competitionId);
    if (first.status !== 200) return first;
    const firstIds = JSON.parse(first.body).filter((item) => item.document)
      .map((item) => item.document.name.split('/').at(-1));
    const expectedFirstCount = Math.min(count,50);
    if (firstIds.length !== expectedFirstCount || firstIds[0] !== 'participant-000' ||
        firstIds.at(-1) !== `participant-${String(expectedFirstCount-1).padStart(3,'0')}`) {
      throw Error(`Unexpected first ranking page at ${count} participants: ${firstIds.length} entries`);
    }
    const second = expectedFirstCount === 50
      ? await orderedProgressBoundaryQuery('student',competitionId,firstIds.at(-1))
      : null;
    if (second && second.status !== 200) return second;
    const secondIds = second ? JSON.parse(second.body).filter((item) => item.document)
      .map((item) => item.document.name.split('/').at(-1)) : [];
    const expectedSecond = count > 50 ? ['participant-050'] : [];
    if (secondIds.join(',') !== expectedSecond.join(',')) {
      throw Error(`Unexpected next ranking page at ${count} participants: ${secondIds.join(',')}`);
    }
  }
  return {status:200,body:'{}'};
},rankBoundaryFixtures);
deny('competition.rank-participant','competition-ranks',()=>update('competitions/c/progress/student','student',{rank:1}));
deny('competition.rank-noninteger','competition-ranks',()=>update('competitions/c/progress/student','student',{rank:'first'}));
deny('competition.rank-zero','competition-ranks',()=>update('competitions/c/progress/student','student',{rank:0}));
// G-01: history follows the parent competition's visibility.
deny('competition.history-private-outsider-get','competition-history',()=>read('competitions/expired/history/h','outsider'));
deny('competition.history-private-outsider-list','competition-history',()=>query('competitions/expired/history','outsider'));
allow('competition.history-private-creator-get','competition-history',()=>read('competitions/expired/history/h','creator'));
allow('competition.history-private-admin-list','competition-history',()=>query('competitions/expired/history','admin'));
allow('competition.history-private-participant-get','competition-history',()=>read('competitions/expired/history/h','student'));
allow('competition.history-private-creators-student-list','competition-history',()=>query('competitions/expired/history','linked'));
// An invitee may open the competition before joining, but not its history.
const expiredInvite = {'competitions/expired/invitations/outsider':{invitedUid:'outsider',status:'pending'}};
allow('competition.history-invitee-parent-get','competition-history',()=>read('competitions/expired','outsider'),expiredInvite);
deny('competition.history-invitee-get','competition-history',()=>read('competitions/expired/history/h','outsider'),expiredInvite);
deny('competition.history-invitee-list','competition-history',()=>query('competitions/expired/history','outsider'),expiredInvite);
allow('competition.history-global-outsider-get','competition-history',()=>read('competitions/expired/history/h','outsider'),{
  'competitions/expired':comp({status:'completed',endDate:stamp,isGlobal:true}),
});
allow('competition.expired-history-create','competition-renewal',()=>create('competitions/expired/history/new','creator',{winners:[]}));
allow('competition.reward-starts-finalization','competition-renewal',()=>batch('creator',[
  write('competitions/reward-ready',{status:'finalizing',rewardStartedAt:stamp},true,['rewardStartedAt']),
]));
allow('competition.reward-completes-finalization','competition-renewal',()=>update('competitions/reward-finalizing','creator',{
  isRewarded:true,status:'completed',
}));
deny('competition.reward-cannot-skip-finalization','competition-renewal',()=>update('competitions/reward-ready','creator',{
  isRewarded:true,status:'completed',
}));
deny('competition.legacy-reactivate','competition-renewal',()=>update('competitions/expired','outsider',{creatorId:'outsider',startDate:stamp,endDate:future,participants:['outsider'],participantsCount:1,status:'active',isRewarded:false}));
deny('competition.admin-direct-reactivate','competition-renewal',()=>update('competitions/expired','admin',{
  startDate:future,endDate:future,status:'active',cycleId:'forged-cycle',cycleNumber:2,
}));
deny('competition.creator-direct-reactivate','competition-renewal',()=>update('competitions/expired','creator',{
  startDate:future,endDate:future,status:'active',cycleId:'forged-cycle',cycleNumber:2,
}));
deny('competition.active-history-create','competition-renewal',()=>create('competitions/c/history/new','creator',{winners:[]}));
deny('competition.join-after-end.rejected','competition-join',()=>update('competitions/join-expired','student',{
  participants:['creator','peer','other-peer','student'],participantsCount:4,
}));
deny('competition.expired-end-date-extension.rejected','competition-end-date',()=>update('competitions/expired','creator',{endDate:future}));
allow('competition.active-end-date-extension.allowed','competition-end-date',()=>update('competitions/c','creator',{endDate:farFuture}));
allow('competition.creator-invite','competition-invites',()=>create('competitions/c/invitations/new','creator',{invitedUid:'student',status:'pending'}));
allow('competition.invitee-respond','competition-invites',()=>update('competitions/c/invitations/i','student',{status:'accepted'}));
deny('competition.invitation-outsider','competition-invites',()=>update('competitions/c/invitations/i','outsider',{status:'accepted'}));
deny('competition.invitation-redirect','competition-invites',()=>update('competitions/c/invitations/i','student',{invitedUid:'outsider'}));

// Both schema generations, both routes, targeted/broadcast, lifecycle deltas.
for(const route of ['assistants','peers']) {
  const target=route==='assistants'?'linked':'peer', key=route==='assistants'?'targetAssistantUid':'targetPeerUid';
  allow(`request.${route}-broadcast`,'competition-request',()=>create('competitions/c/sessions/new','student',session({verificationRoute:route})));
  allow(`request.${route}-target`,'competition-request',()=>create('competitions/c/sessions/new','student',session({verificationRoute:route,[key]:target})));
  for(const invalid of ['outsider','student',42]) deny(`request.${route}-target-${invalid}`,'competition-request',()=>create('competitions/c/sessions/new','student',session({verificationRoute:route,[key]:invalid})));
  const wrongKey=route==='assistants'?'targetPeerUid':'targetAssistantUid';
  deny(`request.${route}-cross-target`,'competition-request',()=>create('competitions/c/sessions/new','student',session({verificationRoute:route,[wrongKey]:target})));
}
deny('request.during-renewal','competition-request',()=>create(
  'competitions/c/sessions/new','student',session(),
),{'competitions/c':comp({renewalState:{phase:'progress'}})});
deny('request.atomic-notifications.client-denied','competition-request',()=>batch('student',[
  write('competitions/c/sessions/new',session({targetPeerUid:'peer'})),
  write('notifications/new',{recipientUid:'peer',senderUid:'student',type:'competitionSessionRequest',title:'Test',referenceId:'compReq:c_new',status:'unread',createdAt:stamp}),
]));
deny('request.invalid-atomic-notifications','competition-request',async()=>{
  const r=await batch('student',[write('competitions/c/sessions/new',session({targetPeerUid:'outsider'})),write('notifications/new',{recipientUid:'outsider',type:'competitionSessionRequest'})]);
  const persisted=await request(doc('notifications/new'),null,'GET',undefined,true);
  if(persisted.status!==404) throw Error('Atomic batch partially committed');
  return r;
});
deny('request.impersonation','competition-request',()=>create('competitions/c/sessions/new','outsider',session()));
deny('request.old-cycle','competition-request',()=>create('competitions/c/sessions/new','student',session({cycleId:'old'})));
deny('request.outside-pages','competition-request',()=>create('competitions/c/sessions/new','student',session({startPage:999,endPage:999,requiredPages:[999]})));
deny('competition.session.create.before-start.rejected','competition-request',()=>create('competitions/c/sessions/new','student',session()),{
  'competitions/c':comp({startDate:future}),
});
deny('competition.session.create.after-end.rejected','competition-request',()=>create('competitions/c/sessions/new','student',session()),{
  'competitions/c':comp({endDate:stamp}),
});
allow('competition.session.create.inside-window.allowed','competition-request',()=>create('competitions/c/sessions/new','student',session()));
allow('request.old-client-omits-cycle','competition-legacy',()=>{const v=session();delete v.cycleId;return create('competitions/c/sessions/new','student',v);});
allow('request.legacy-peer','competition-legacy',()=>{const v=session();delete v.verificationRoute;return create('competitions/legacy/sessions/new','student',v);});
allow('request.null-route-legacy','competition-legacy',()=>{const v=session();delete v.verificationRoute;return create('competitions/null-route/sessions/new','student',v);});
allow('accept.peer-target','competition-accept',()=>update('competitions/c/sessions/target-peer','peer',acceptance('peer')));
deny('accept.wrong-peer','competition-accept',()=>update('competitions/c/sessions/target-peer','other-peer',acceptance('other-peer')));
allow('accept.linked-not-participant','competition-accept',()=>update('competitions/c/sessions/assistant','linked',acceptance('linked',false)));
deny('accept.removed-assistant','competition-accept',()=>update('competitions/c/sessions/assistant','linked',acceptance('linked',false)),{'users/student':{role:'student',assistants:['creator']}});
deny('accept.self','competition-accept',()=>update('competitions/c/sessions/pending','student',acceptance('student')));
deny('accept.outsider','competition-accept',()=>update('competitions/c/sessions/pending','outsider',acceptance('outsider')));
for(const [c,u,peer] of [['legacy','peer',true],['designated','linked',false]]) {
  const v=session();delete v.verificationRoute;
  allow(`accept.${c}`,'competition-legacy',()=>update(`competitions/${c}/sessions/old`,u,acceptance(u,peer)),{[`competitions/${c}/sessions/old`]:v});
}
allow('cancel.student-pending','competition-cancel',()=>update('competitions/c/sessions/pending','student',{status:'cancelled',endedAt:stamp,cancelledBy:'student'}));
allow('cancel.verifier-active','competition-cancel',()=>update('competitions/c/sessions/active','linked',{status:'cancelled',endedAt:stamp,cancelledBy:'linked'}));
allow('cancel.verifier-active.legacy-malformed-student','competition-cancel',()=>update(
  'competitions/c/sessions/active','linked',{status:'cancelled',endedAt:stamp,cancelledBy:'linked'},
),{'competitions/c/sessions/active':session({studentId:'',verifierId:'linked',status:'active',verificationRoute:'assistants'})});
deny('cancel.pending-assistant','competition-cancel',()=>update('competitions/c/sessions/assistant','linked',{status:'cancelled',endedAt:stamp,cancelledBy:'linked'}));
deny('cancel.forged-actor','competition-cancel',()=>update('competitions/c/sessions/pending','student',{status:'cancelled',endedAt:stamp,cancelledBy:'linked'}));
allow('cancel.actual-active-request-caller','competition-cancel',()=>update('competitions/c/sessions/pending','student',{status:'cancelled',endedAt:stamp,cancelledBy:'student'}));
deny('complete.direct-linked-verifier-denied','competition-complete',()=>update('competitions/c/sessions/active','linked',completion()));
deny('competition.session.client-complete.rejected','competition-complete',()=>update('competitions/c/sessions/active','linked',completion()));
deny('complete.direct-peer-verifier-denied','competition-complete',()=>update('competitions/c/sessions/active-peer','peer',completion()));
deny('complete.direct-verifier-after-unlink-denied','competition-complete',()=>update('competitions/c/sessions/active','linked',completion()),{'users/student':{role:'student',assistants:[]}});
deny('complete.direct-zero-approved-denied','competition-complete',()=>update('competitions/c/sessions/active','linked',completion({qualityPassed:false,qualityScore:0,completedPages:[],pageScores:{}})));
deny('complete.unchanged-empty-mistakes','competition-complete',()=>update('competitions/c/sessions/active','linked',completion({mistakes:{}})));
deny('complete.student','competition-complete',()=>update('competitions/c/sessions/active','student',completion()));
deny('complete.wrong-verifier','competition-complete',()=>update('competitions/c/sessions/active','creator',completion()));
deny('complete.repeat','competition-complete',()=>update('competitions/c/sessions/complete','peer',completion()));
deny('complete.noninteger-pages','competition-validation',()=>update('competitions/c/sessions/active','linked',completion({completedPages:['invalid',999]})));
deny('complete.bad-score-map','competition-validation',()=>update('competitions/c/sessions/active','linked',completion({pageScores:'invalid'})));
deny('complete.score-out-of-range','competition-validation',()=>update('competitions/c/sessions/active','linked',completion({pageScores:{'1':1000},qualityScore:1000})));
deny('complete.unrequested-page','competition-validation',()=>update('competitions/c/sessions/active','linked',completion({completedPages:[6],pageScores:{'6':100}})));
deny('complete.direct-assistant-rank-batch-denied','competition-complete',()=>batch('linked',[
  write('competitions/c/sessions/active',completion(),true),
  write('competitions/c/progress/student',{completedPages:[1],progressPercent:20},true),
]));
deny('complete.direct-peer-progress-batch-denied','competition-complete',()=>batch('peer',[
  write('competitions/c/sessions/active-peer',completion(),true),
  write('competitions/c/progress/student',{completedPages:[1],progressPercent:20},true),
]));
deny('competition.progress.client-update.rejected','competition-progress',()=>batch('student',[
  write('competitions/recitation/progress/student',{
    completedPages:[1],progressPercent:5,rankScore:5,completedCount:1,
    rankTieAt:stamp,lastUpdated:stamp,lastReadingType:'vocal',
    vocalPagesCount:1,visualPagesCount:0,cycleId:'cycle-1',
  },true,['rankTieAt','lastUpdated']),
]));
deny('complete.persisted-before-rank-denied','competition-complete',async()=>{
  const completed=await batch('linked',[
    write('competitions/c/sessions/active',completion(),true),
    write('competitions/c/progress/student',{completedPages:[1],progressPercent:20},true),
  ]);
  if(completed.status===200) throw Error('Direct client completion unexpectedly committed');
  const persisted=await read('competitions/c/sessions/active','student');
  if(JSON.parse(persisted.body).fields?.status?.stringValue!=='active') throw Error('Denied batch partially committed');
  return completed;
});
allow('join.student-first-seen','competition-presence',()=>update('competitions/c/sessions/active','student',{studentJoinedAt:stamp}));
deny('join.verifier-cannot-forge','competition-presence',()=>update('competitions/c/sessions/active','linked',{studentJoinedAt:stamp}));
deny('join.terminal','competition-presence',()=>update('competitions/c/sessions/complete','student',{studentJoinedAt:stamp}));
allow('mic.student','competition-microphone',()=>update('competitions/c/sessions/active','student',{isStudentMuted:true}));
deny('mic.outsider','competition-microphone',()=>update('competitions/c/sessions/active','outsider',{isStudentMuted:true}));
deny('quality-record.client-write','sessionQualityRecords',()=>create('sessionQualityRecords/session-1','assistant-1',{studentUid:'student-1',recordedBy:'assistant-1',recordedAt:stamp}));
deny('request.mutate-target','competition-immutability',()=>update('competitions/c/sessions/target-peer','student',{targetPeerUid:'other-peer'}));
deny('request.mutate-cycle','competition-immutability',()=>update('competitions/c/sessions/pending','student',{cycleId:'old'}));
deny('request.mutate-pages','competition-immutability',()=>update('competitions/c/sessions/pending','student',{requiredPages:[999]}));
allow('reading.history-actual-path','recitation-history',()=>create('students/student/evaluations/b/recitation_history/new','student',{timestamp:stamp,elapsedSeconds:30,selectedPace:'tadweer',minRequiredTime:5,isVocalRead:true}));

// Exercise the trust-root exploit locally, without touching any real users.
deny('users.escalation-chain','users',async()=>{
  const first=await update('users/outsider','outsider',{role:'admin'});
  if(first.status!==200) return first;
  return read('settings/advanced_ai_config','outsider');
});

async function main() {
  const started=Date.now();
  const ids=new Set();
  for(const c of cases) {if(ids.has(c.id))throw Error('Duplicate case: '+c.id);ids.add(c.id);}
  for(const id of Object.keys(known.cases)) if(!ids.has(id)) throw Error('Stale known-defect entry: '+id);
  const filter=process.env.FIRESTORE_POLICY_CASE;
  const casesToRun=filter?cases.filter(c=>c.id===filter):cases;
  if(!casesToRun.length) throw Error('No policy case matched FIRESTORE_POLICY_CASE');
  const results=[];
  for(const c of casesToRun) {
    try {
      await reset(c.overrides);
      const response=await c.run();
      const defect=known.cases[c.id];
      const verdict=response.status===c.desired?(defect?'IMPROVED':'PASS'):
        defect&&response.status===defect.observed?'KNOWN_DEFECT':'REGRESSION';
      results.push({id:c.id,feature:c.feature,desired:c.desired,actual:response.status,verdict,...(defect?{issue:defect.issue}:{}),...(response.evidence?{evidence:response.evidence}:{}),...(verdict==='REGRESSION'?{error:response.body.slice(0,1500)}:{})});
      if(verdict!=='PASS') console.log(`${verdict} ${c.id}: desired ${c.desired}, got ${response.status}`);
    } catch(e) {
      results.push({id:c.id,feature:c.feature,desired:c.desired,verdict:'ERROR',error:String(e)});
      console.error(`ERROR ${c.id}: ${e}`);
    }
  }
  let coverageSaved=false;
  try {
    const r=await request(`/emulator/v1/projects/${project}:ruleCoverage`,null);
    if(r.status!==200) throw Error('Rule coverage unavailable: HTTP '+r.status);
    if(r.status===200) {
      fs.writeFileSync(path.join(out,'ruleCoverage.json'),r.body);coverageSaved=true;
      const coverage=JSON.parse(r.body);
      const expressions=coverage.report.map(e=>({line:e.sourcePosition.line,column:e.sourcePosition.column,evaluations:(e.values??[]).reduce((n,v)=>n+(v.count??0),0),trueCount:(e.values??[]).filter(v=>v.value?.boolValue===true).reduce((n,v)=>n+v.count,0),falseCount:(e.values??[]).filter(v=>v.value?.boolValue===false).reduce((n,v)=>n+v.count,0)}));
      fs.writeFileSync(path.join(out,'coverage-summary.json'),JSON.stringify({note:'Expression evaluations only; not a claim of complete branch or feature coverage.',expressions},null,2)+'\n');
      const loaded=coverage.rules?.files?.find(f=>f.content)?.content;
      if(loaded!==fs.readFileSync(path.join(root,'firestore.rules'),'utf8')) throw Error('Emulator loaded rules differ from workspace rules');
    }
  } catch(e) {
    results.push({id:'harness.loaded-rules',feature:'test-harness',verdict:'ERROR',error:String(e)});
    console.error('Coverage/source verification failed: '+e);
  }
  const counts=Object.fromEntries(['PASS','KNOWN_DEFECT','IMPROVED','REGRESSION','ERROR'].map(v=>[v,results.filter(r=>r.verdict===v).length]));
  let commit='unavailable'; try{commit=execFileSync('git',['rev-parse','HEAD'],{cwd:root,encoding:'utf8'}).trim();}catch{}
  const report={schemaVersion:1,at:new Date().toISOString(),mode,project,host,commit,rulesSHA256:crypto.createHash('sha256').update(fs.readFileSync(path.join(root,'firestore.rules'))).digest('hex'),durationSeconds:(Date.now()-started)/1000,total:results.length,counts,coverageSaved,strictPass:results.every(r=>['PASS','IMPROVED'].includes(r.verdict)),results};
  fs.writeFileSync(path.join(out,'results.json'),JSON.stringify(report,null,2)+'\n');
  console.log(JSON.stringify({total:report.total,counts,strictPass:report.strictPass,durationSeconds:report.durationSeconds,results:path.join(out,'results.json')}));
  if(counts.REGRESSION||counts.ERROR||(mode==='strict'&&counts.KNOWN_DEFECT)) process.exitCode=1;
}
main().catch(e=>{console.error(e);process.exitCode=1;});
