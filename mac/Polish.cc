// A short-lived, stdin-only helper. No listening socket or stored prompts.
#include <llama.h>
#include <cstdio>
#include <string>
#include <vector>
#include <unistd.h>
#include <sys/resource.h>
int main(int argc,char **argv) {
    if (argc!=2) return 1;
    alarm(35);
    setpriority(PRIO_PROCESS,0,10);
    std::string input;
    int c;
    while ((c=getchar())!=EOF && input.size()<24000) input+=(char)c;
    if (input.empty() || input.size()>=24000) return 2;
    llama_log_set([](ggml_log_level,const char*,void*){},nullptr);
    llama_backend_init();
    auto mp=llama_model_default_params();
    mp.n_gpu_layers=0;
    auto model=llama_model_load_from_file(argv[1],mp);
    if (!model) return 3;
    auto vocab=llama_model_get_vocab(model);
    auto cp=llama_context_default_params();
    cp.n_ctx=2048; cp.n_batch=256; cp.n_threads=2; cp.n_threads_batch=2;
    auto ctx=llama_init_from_model(model,cp);
    if (!ctx) return 4;
    std::vector<llama_token> ids(2048);
    int n=llama_tokenize(vocab,input.data(),input.size(),ids.data(),ids.size(),false,true);
    if (n<=0 || n>1536) return 5;
    auto sampler=llama_sampler_init_greedy();
    for (int i=0;i<n;i+=256) {
        if (llama_decode(ctx,llama_batch_get_one(ids.data()+i,std::min(256,n-i)))) return 6;
    }
    for (int i=0;i<512;i++) {
        auto t=llama_sampler_sample(sampler,ctx,-1);
        if (llama_vocab_is_eog(vocab,t)) return 0;
        char chunk[256];
        int size=llama_token_to_piece(vocab,t,chunk,sizeof chunk,0,false);
        if (size<0 || fwrite(chunk,1,size,stdout)!=(size_t)size) return 7;
        if (llama_decode(ctx,llama_batch_get_one(&t,1))) return 8;
    }
    return 9;
}
