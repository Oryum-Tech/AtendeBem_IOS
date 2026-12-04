# Aquisição móvel — alterações preparadas em 04/12/2026

## Escopo e estado
Alteração preparada para PR em rascunho, sem bump de versão ou publicação de build. O usuário autorizou o rollout coordenado, mas a integração nativa depende do vínculo com a versão distribuída e dos testes abaixo. Nada foi enviado à Apple ou ao Google.

Base iOS: Oryum-Tech/AtendeBem_IOS, commit ec5018f040c9cdbf30808a74d3a097d669be6020. A árvore não contém AGENTS.md. Configuração do código: io.atendebem.app, versão 1.3.0, build 40. A ficha pública identificada é app 6762195438, versão 1.3.1. Não foi demonstrado o vínculo entre esse código e o binário publicado.

A outra branch disponível, ux/sem-ultima-atualizacao, commit d417cac9124ebf43330795e18ec33a4560fe7527, também informa versão 1.3.0, build 40. A diferença de código se limita a Components.swift e PatientsView.swift. O cadastro é idêntico ao de main e a busca de referências StoreKit no app/pacote também não encontrou integração. Essa branch não resolve a rastreabilidade de 1.3.1.

Android: a loja usa io.atendebem.android. O repositório atendebem-mobile conhecido usa br.com.atendebem.mobile. A busca por io.atendebem.android na organização só retornou a referência na landing. Não foi alterado esse outro aplicativo.

## Rastreabilidade verificada em 04/12/2026

- As duas branches iOS continuam nos commits acima. O GitHub não retornou tags nem releases para esse repositório. A execução Actions mais recente é a de 20/10/2026, commit d417cac9124ebf43330795e18ec33a4560fe7527, com conclusão failure e sem artefatos. Esses metadados não identificam a causa da falha nem comprovam teste do app 1.3.1.
- O documento histórico `Config/XcodeCloud.plan.json` liga o produto Apple a este repositório e registra o archive 1.3.0 (10001), revisão 30d8cb48b578019a56b13c616e48162b8e122360. É um plano e registro anterior, não uma consulta à configuração atual da Apple. Não vincula a versão pública 1.3.1 a uma revisão.
- O workflow `.github/workflows/ios-validation.yml` faz testes Python, testes Swift e build de simulador sem assinatura; não contém publicação. O fluxo de archive descrito para Xcode Cloud usa main e ação manual. Este PR deve permanecer em rascunho até a reconciliação da fonte distribuída.
- O repositório Android candidato possui somente main, revisão 0c526da64dc053a0002ffb6181d4609820b28c52, e não retornou tags, releases ou execuções Actions. Isso não identifica o fonte de io.atendebem.android; não é evidência de defeito no aplicativo da loja.

Referências verificáveis: [branches iOS](https://github.com/Oryum-Tech/AtendeBem_IOS/branches), [última execução iOS observada](https://github.com/Oryum-Tech/AtendeBem_IOS/actions/runs/39423914460), [fonte Android candidato](https://github.com/Oryum-Tech/atendebem-mobile/tree/0c526da64dc053a0002ffb6181d4609820b28c52).

## Código iOS preparado
- Acesso direto “Criar minha conta” na entrada, sem obrigar a passagem pela apresentação.
- A apresentação permanece disponível; login, MFA e cadastro mantêm seus caminhos.
- Uma única elegibilidade de cadastro gratuito: prazo positivo confirmado pelo catálogo e sem cartão.
- O texto de prazo continua vindo do serviço. Quando o catálogo aprovado conceder 30 dias, o app exibirá 30; até lá, não inventará essa oferta.
- Removido o texto operacional fixo de mínimo 14 dias do estado sem oferta.
- O cadastro envia `plataformaCadastro: "ios"`, um identificador operacional fixo, junto à origem já existente. Não envia ID de aparelho, campanha ou dado clínico adicional. Esse campo permite distinguir cadastros futuros quando o serviço de identidade o encaminha ao billing; não classifica cadastros antigos.
- Mantidos aceite explícito de termos, bloqueio de envios duplicados, proteção de resultados incertos, ausência de checkout externo e isolamento de credenciais.

## Textos de loja
Os JSONs ao lado são candidatos, não substituem o conjunto atual de release.
- Android: explica público, conta existente, rotina e permissões sem inserir link ou convite para checkout externo.
- iOS: destaca rotina e começo da jornada. Mantém a proposta pública de assinatura Apple, sujeita à confirmação abaixo.
- Não se fixa prazo de teste da Apple, preço ou promoção de 30 dias que não tenha sido verificada no checkout nativo.
- O texto “Novidades” só pode acompanhar uma versão que realmente inclua o patch e passe os testes.
- Não altera declarações de privacidade, classificação etária, preços, produtos ou termos da conta da loja.
- As limitações clínicas e a necessidade de revisão profissional foram preservadas em texto mais claro.
- O URL de suporte sugerido /perguntas precisa permanecer disponível na publicação coordenada.

## Validação necessária antes de publicar
1. Identificar a origem e o número do build 1.3.1 efetivamente distribuído e transportar o patch para essa linha, sem rebaixar versão.
2. Compilar com Xcode e executar os testes Core/UI da revisão integrada.
3. Testar iPhone e iPad sem sessão: acesso direto ao cadastro, plano, prazo efetivo, termos desmarcados, teclado, VoiceOver e fonte ampliada.
4. Usar uma conta sintética de homologação para concluir cadastro e validar prazo no servidor. Nunca criar paciente real para verificar ativação comercial.
5. No sandbox Apple, confirmar: produtos carregados, preço/moeda/período corretos, compra cancelada/pendente/aprovada, fechamento do app e reabertura, restauração, sessão expirada e vínculo com a conta correta.
6. Confrontar transação verificada com o provedor app_store do backend, incluindo renovação, expiração, cancelamento e reembolso. Não atribuir compra confirmada a mero toque no botão ou status de interface.
7. Rejeitar transações de outro bundle/ambiente/conta; restaurar sem duplicar assinatura.
8. Confirmar ausência de compra ou redirecionamento externo indevido em cada storefront.
9. Para Android, localizar o código e build de io.atendebem.android antes de fazer alteração nativa. Verificar cadastro/recuperação com o binário efetivo; o snapshot ReactNative distinto não serve como prova.
10. Capturar telas reais das versões candidatas, somente com dados sintéticos, e conferir cada afirmação dos textos.
11. Integrar o contrato `plataformaCadastro` primeiro no billing e no serviço de identidade. Confirmar que `/v1/onboarding` aceita e encaminha `ios` sem confundir o campo com campanha, origem de pagamento ou comprovação de compra. Testar antes de distribuir o app para evitar rejeição por validação de campos desconhecidos.

Compra/restauração: o módulo Apple no servidor existe e a ficha pública promete o fluxo, mas o snapshot iOS inspecionado não contém referência StoreKit. Isso é uma lacuna de rastreabilidade e teste, não prova de que a versão publicada falha. Não foi criado código de compra especulativo sobre uma linha antiga.

## Capturas propostas
Produzir com o aplicativo real e registrar versão/build, dispositivo e revisão de dados sintéticos.
- Agenda: “O próximo atendimento, à mão”.
- Histórico: “Informações disponíveis, com contexto”.
- Equipe: “Cada perfil, seus acessos”.
- Entrada iOS: “Comece pelo cadastro ou entre na sua conta”.
- Entrada Android: “Acesse a conta da sua clínica”.
Não usar imagens geradas como se fossem capturas, avaliações inventadas, números de clientes ou resultados clínicos sem prova.

## Fontes oficiais consultadas
- Apple App Review Guidelines, 3.1.1, 3.1.2, 3.1.3: https://developer.apple.com/app-store/review/guidelines/
- Google Play Payments: https://support.google.com/googleplay/android-developer/answer/9858738?hl=en-GB
- Google Payments FAQ: https://support.google.com/googleplay/android-developer/answer/10281818?hl=en
- Limites Google Play: https://support.google.com/googleplay/android-developer/answer/9859152?rd=2
- Limites Apple: https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/
- Nome/subtítulo Apple: https://developer.apple.com/help/app-store-connect/reference/app-information/app-and-compliance-information/
- Ficha Android: https://play.google.com/store/apps/details?id=io.atendebem.android
- Ficha iOS Brasil: https://apps.apple.com/br/app/atendebem-gest%C3%A3o-cl%C3%ADnica/id6762195438

A condição de serviço para organizações não deve ser aplicada automaticamente a todas as vendas individuais. Este pacote não presume elegibilidade a exceções regionais de pagamento nem configura programa alternativo.
