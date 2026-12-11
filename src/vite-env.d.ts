/// <reference types="vite/client" />

interface ImportMetaEnv {
  readonly VITE_SUPABASE_URL?: string;
  readonly VITE_SUPABASE_ANON_KEY?: string;
}
interface ImportMeta {
  readonly env: ImportMetaEnv;
}

// 오디오 워클릿은 인라인(data:)이 아닌 별도 파일 주소로 불러옵니다.
declare module '*?url&no-inline' {
  const src: string;
  export default src;
}
