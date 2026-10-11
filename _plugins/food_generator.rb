require 'json'

module Jekyll
  # 한글 조사 + 데이터 기반 문장 도우미
  module FoodText
    module_function

    AMBIG = {}   # 여러 시도에 같은 이름이 있는 시군구(중구·북구 등)

    def clean_tail(s)
      s.to_s.strip.sub(/[\s\)\]\}\>'"”’.,!?~·\-]+\z/, '')
    end

    def hangul_tail?(s)
      c = clean_tail(s)[-1]
      !c.nil? && c.ord >= 0xAC00 && c.ord <= 0xD7A3
    end

    def batchim?(s)
      c = clean_tail(s)[-1]
      return false if c.nil?
      o = c.ord
      return (o - 0xAC00) % 28 != 0 if o >= 0xAC00 && o <= 0xD7A3
      false
    end

    def josa(word, with_b, without_b)
      return "#{word}#{with_b}(#{without_b})" unless hangul_tail?(word)
      word.to_s + (batchim?(word) ? with_b : without_b)
    end

    def i_ga(w);     josa(w, '이', '가'); end
    def eun_neun(w); josa(w, '은', '는'); end
    def eul_reul(w); josa(w, '을', '를'); end

    def sg_name(do_short, sg)
      AMBIG[sg] ? "#{do_short} #{sg}" : sg
    end

    def fmt(n)
      n.to_i.to_s.reverse.scan(/\d{1,3}/).join(',').reverse
    end
  end

  class FoodPageGenerator < Generator
    safe true
    priority :normal

    MIN_PAGE = 6   # scripts/process_data.py 의 MIN_PAGE 와 같아야 함
    NEIGHBORS = 12
    LIST_CAP = 24

    # cat => [slug, icon, kw(문장용 명사), about, tips]
    CATS = [
      ['치킨', 'chicken', '🍗', '치킨집', '치킨집은 상호에 치킨·통닭·닭강정이 들어가거나 호프/통닭·통닭(치킨) 업태로 신고한 일반음식점입니다. 프랜차이즈와 동네 통닭집이 함께 등록돼 있습니다.',
       ['배달 가능 지역과 최소 주문 금액, 배달비를 확인하세요.', '매장 취식이 가능한지, 주류 판매 여부를 물어보세요.', '단체 주문은 조리 시간이 길어지니 미리 예약하세요.']],
      ['피자', 'pizza', '🍕', '피자집', '피자집은 상호에 피자가 들어가는 일반음식점입니다. 프랜차이즈 피자와 동네 수제 피자 가게가 함께 등록돼 있습니다.',
       ['포장 할인과 배달 할인 조건을 비교해 보세요.', '도우·토핑 선택과 사이즈별 가격을 확인하세요.', '알레르기 유발 식재료 표기를 확인하세요.']],
      ['족발·보쌈', 'jokbal', '🐖', '족발·보쌈집', '족발·보쌈집은 상호에 족발이나 보쌈이 들어간 일반음식점입니다. 배달 전문 매장과 홀 영업 매장이 섞여 있습니다.',
       ['배달 전문인지 매장 식사도 가능한지 확인하세요.', '야간 영업 시간과 배달 마감 시간을 물어보세요.', '포장·배달 시 기본 반찬 구성이 다를 수 있습니다.']],
      ['국밥·탕', 'gukbap', '🍲', '국밥·탕집', '국밥·탕집은 탕류(보신용) 업태이거나 상호에 국밥·해장국·설렁탕·감자탕·삼계탕 등이 들어간 일반음식점입니다.',
       ['영업 시간(24시간 여부)과 브레이크 타임을 확인하세요.', '인기 메뉴는 재료 소진으로 일찍 마감할 수 있습니다.', '포장 용기 비용이 따로 붙는지 물어보세요.']],
      ['국수·냉면', 'noodle', '🍜', '국수·냉면집', '국수·냉면집은 냉면집 업태이거나 상호에 칼국수·국수·냉면·막국수·우동·수제비·쌀국수 등이 들어간 일반음식점입니다.',
       ['계절 메뉴(냉면은 여름 위주)의 판매 기간을 확인하세요.', '면 추가·곱빼기 요금을 물어보세요.', '점심 시간대는 대기가 길 수 있습니다.']],
      ['고깃집', 'bbq', '🥩', '고깃집', '고깃집은 식육(숯불구이) 업태이거나 상호에 고기·갈비·삼겹·구이·한우·막창·곱창 등이 들어간 일반음식점입니다.',
       ['1인분 기준 중량과 가격, 인원 수 제한을 확인하세요.', '예약이 필요한 곳이 많고 단체석 가능 여부가 다릅니다.', '주차 가능 여부와 대리운전 안내를 미리 확인하세요.']],
      ['중국집', 'chinese', '🥢', '중국집', '중국집은 중국식 업태이거나 상호에 짜장·짬뽕·반점·중화·마라 등이 들어간 일반음식점입니다. 배달 전문과 홀 영업이 섞여 있습니다.',
       ['배달 가능 지역과 최소 주문 금액, 철가방 반납 여부를 확인하세요.', '코스 요리는 예약이 필요한 경우가 많습니다.', '일요일·공휴일 휴무 여부를 물어보세요.']],
      ['일식', 'japanese', '🍣', '일식집', '일식집은 일식 업태이거나 상호에 초밥·스시·돈가스·이자카야·오마카세 등이 들어간 일반음식점입니다.',
       ['오마카세·코스는 예약과 취소 규정을 확인하세요.', '점심 특선과 저녁 메뉴 가격 차이를 물어보세요.', '날생선 메뉴는 신선도와 원산지 표기를 확인하세요.']],
      ['횟집·해산물', 'seafood', '🐟', '횟집·해산물집', '횟집·해산물집은 횟집·복어취급 업태이거나 상호에 활어·물회·대게·조개·장어·해물 등이 들어간 일반음식점입니다.',
       ['시가 메뉴는 주문 전에 가격과 양을 확인하세요.', '원산지 표기와 활어 상태를 확인하세요.', '단체·가족 모임은 예약이 안전합니다.']],
      ['분식', 'bunsik', '🍢', '분식집', '분식집은 분식·김밥(도시락) 업태이거나 상호에 김밥·떡볶이·분식·순대·튀김·토스트 등이 들어간 일반음식점입니다.',
       ['점심·하교 시간대는 혼잡해 포장 주문이 빠를 수 있습니다.', '배달앱과 매장 가격이 다른지 확인하세요.', '매운 정도 선택이 가능한지 물어보세요.']],
      ['양식', 'western', '🍝', '양식당', '양식당은 경양식·외국음식전문점·패밀리레스토랑 업태이거나 상호에 파스타·스테이크·레스토랑 등이 들어간 일반음식점입니다.',
       ['예약과 노쇼 위약 규정을 확인하세요.', '코스·세트 메뉴 구성과 가격을 물어보세요.', '주류 반입(콜키지) 가능 여부를 확인하세요.']],
      ['뷔페', 'buffet', '🍽️', '뷔페', '뷔페는 뷔페식 업태이거나 상호에 뷔페·부페가 들어간 일반음식점입니다.',
       ['이용 시간 제한과 주중·주말 요금 차이를 확인하세요.', '어린이·경로 할인 기준을 물어보세요.', '단체 예약은 룸 배정이 필요할 수 있습니다.']],
      ['패스트푸드', 'fastfood', '🍔', '패스트푸드점', '패스트푸드점은 패스트푸드 업태이거나 상호에 버거·맥도날드·롯데리아 등이 들어간 일반음식점·휴게음식점입니다.',
       ['배달과 매장 가격이 다를 수 있습니다.', '키오스크·모바일 주문 할인 여부를 확인하세요.', '24시간·심야 영업 여부는 매장마다 다릅니다.']],
      ['호프·술집', 'pub', '🍺', '호프·술집', '호프·술집은 호프/통닭, 정종/대포집/소주방, 감성주점 업태의 일반음식점입니다. 상호에 치킨이 들어가는 곳은 치킨으로 분류했습니다.',
       ['영업 시작·마감 시간과 예약 가능 여부를 확인하세요.', '단체석·룸 여부와 안주 메뉴를 물어보세요.', '대리운전·택시 이용 방법을 미리 확인하세요.']],
      ['카페', 'cafe', '☕', '카페', '카페는 휴게음식점(커피숍·다방·전통찻집·떡카페·키즈카페·아이스크림)과 일반음식점 중 까페·라이브카페로 신고한 곳입니다.',
       ['영업 시간과 마지막 주문 시간을 확인하세요.', '노트북·장시간 이용 가능 여부는 매장마다 다릅니다.', '주차 가능 여부와 반려동물 동반 가능 여부를 물어보세요.']],
      ['베이커리', 'bakery', '🥐', '빵집·베이커리', '빵집·베이커리는 제과점영업(과자점 포함)으로 신고한 업소입니다. 프랜차이즈와 동네 빵집이 함께 등록돼 있습니다.',
       ['인기 빵은 오전에 소진될 수 있어 영업 시작 시간대를 노려 보세요.', '케이크는 사전 예약과 픽업 시간을 확인하세요.', '알레르기 유발 식재료 표기를 확인하세요.']],
      ['한식', 'korean', '🍚', '한식당', '한식당은 한식 업태의 일반음식점입니다. 백반·찌개·전골·한정식 등 다양한 메뉴가 포함돼 있고, 상호에 다른 종류(고기·국밥·국수 등) 단어가 들어가면 해당 종류로 분류했습니다.',
       ['점심 백반 등 대표 메뉴의 가격과 영업 시간을 확인하세요.', '브레이크 타임과 정기 휴무일을 물어보세요.', '단체 예약은 룸·좌석 구성을 확인하세요.']],
      ['기타 식당', 'etc', '🍴', '기타 식당', '기타 식당은 일반음식점 중 업태가 \'기타\'로 신고됐고 상호로 종류를 가리기 어려운 업소입니다. 실제 메뉴는 매장마다 다릅니다.',
       ['메뉴와 가격은 방문 전 전화로 확인하세요.', '영업 시간과 정기 휴무일을 확인하세요.', '배달 가능 여부는 업소마다 다릅니다.']]
    ].freeze

    CAT_BY_LABEL = CATS.each_with_object({}) do |c, h|
      h[c[0]] = { 'cat' => c[0], 'slug' => c[1], 'icon' => c[2], 'kw' => c[3], 'about' => c[4], 'tips' => c[5] }
    end.freeze

    def generate(site)
      dongs = []
      Dir.glob(File.join(site.source, '_rawdata', 'fd_*.json')).sort.each { |p| dongs.concat(load_json(p)) }
      return if dongs.empty?
      year = Time.now.getlocal('+09:00').year
      FoodText::AMBIG.clear
      dongs.group_by { |d| d['sg'] }.each { |sg, l| FoodText::AMBIG[sg] = true if l.map { |d| d['do'] }.uniq.size > 1 }

      # ---- 집계 ----
      cat_total = Hash.new(0)
      do_cat = Hash.new(0)
      sg_cat = Hash.new(0)
      dongs.each do |d|
        d['cats'].each do |c|
          cat_total[c['cat']] += c['n']
          do_cat[[d['do'], c['cat']]] += c['n']
          sg_cat[[d['do'], d['sg'], c['cat']]] += c['n']
        end
      end
      # 시군구 안에서 종류별 동 순위 [[dong, n], ...]
      sg_cat_dongs = Hash.new { |h, k| h[k] = [] }
      dongs.each { |d| d['cats'].each { |c| sg_cat_dongs[[d['do'], d['sg'], c['cat']]] << [d['dong'], c['n']] } }
      sg_cat_dongs.each_value { |l| l.sort_by! { |dn, n| [-n, dn] } }

      counts = { dong: 0, sg: 0, cat_dong: 0, cat_sg: 0 }
      combo_list = []
      total = dongs.sum { |d| d['total'] }
      by_do = dongs.group_by { |d| d['do'] }
      cats_present = CATS.map { |c| c[0] }.select { |c| cat_total[c] > 0 }

      by_do.each do |do_short, d_list|
        by_sg = d_list.group_by { |d| d['sg'] }
        site.pages << DoPage.new(site, do_short, d_list, by_sg, cats_present, do_cat, year)

        by_sg.each do |sg, sg_list|
          sg_slug = sg_list.first['sgSlug']
          site.pages << SigunguPage.new(site, do_short, sg, sg_slug, sg_list, cats_present, sg_cat, sg_cat_dongs, year)
          counts[:sg] += 1

          cats_present.each do |cat|
            n = sg_cat[[do_short, sg, cat]]
            next if n.zero?
            site.pages << CatListPage.new(site, 'sg', cat, do_short, sg, sg_slug, nil, sg_list, sg_cat_dongs, n, year)
            counts[:cat_sg] += 1
            combo_list << { 'url' => "/cat/#{CAT_BY_LABEL[cat]['slug']}/#{do_short}/#{sg_slug}/", 'label' => "#{FoodText.sg_name(do_short, sg)} #{CAT_BY_LABEL[cat]['kw']}", 'do' => do_short, 'count' => n }
          end

          sg_list.each do |d|
            site.pages << DongPage.new(site, d, sg_list, cats_present, sg_cat_dongs, year)
            counts[:dong] += 1
            d['cats'].each do |c|
              next if c['n'] < MIN_PAGE
              site.pages << CatListPage.new(site, 'dong', c['cat'], do_short, sg, sg_slug, d, sg_list, sg_cat_dongs, c['n'], year)
              counts[:cat_dong] += 1
            end
          end
        end

        cats_present.each do |cat|
          next if do_cat[[do_short, cat]].zero?
          site.pages << CatDoPage.new(site, cat, do_short, by_sg, sg_cat, do_cat[[do_short, cat]], year)
        end
      end

      cats_present.each { |cat| site.pages << CatPage.new(site, cat, by_do, do_cat, cat_total[cat], year) }
      site.pages << CatIndexPage.new(site, cats_present, cat_total)

      site.data['food_stats'] = {
        'total' => total,
        'total_fmt' => FoodText.fmt(total),
        'dong_count' => FoodText.fmt(counts[:dong]),
        'cats' => cats_present.map { |c| i = CAT_BY_LABEL[c]; { 'label' => c, 'slug' => i['slug'], 'icon' => i['icon'], 'count' => cat_total[c], 'count_fmt' => FoodText.fmt(cat_total[c]) } },
        'do_counts' => by_do.map { |d, l| { 'name' => d, 'count' => FoodText.fmt(l.sum { |x| x['total'] }) } },
        'top_combos' => combo_list.sort_by { |h| [-h['count'], h['url']] }.first(30),
        'year' => year
      }
      Jekyll.logger.info 'FoodGenerator:', "시군구 #{counts[:sg]} / 동 #{counts[:dong]} / 종류×시군구 #{counts[:cat_sg]} / 종류×동 #{counts[:cat_dong]} / 업소 #{total}"
    end

    private

    def load_json(path)
      JSON.parse(File.read(path, encoding: 'utf-8'))
    rescue => e
      Jekyll.logger.warn 'FoodGenerator:', "#{path} 로드 실패: #{e.message}"
      []
    end
  end

  class FoodBasePage < Page
    def setup(site, dir, layout)
      @site = site
      @base = site.source
      @dir = dir
      @name = 'index.html'
      process(@name)
      read_yaml(File.join(@base, '_layouts'), "#{layout}.html")
      data['layout'] = layout
    end

    def seo(title, desc)
      data['title'] = title
      data['description'] = desc[0, 155]
    end

    def make_faq(pairs)
      data['faq'] = pairs.map { |q, a| { 'q' => q, 'a' => a } }
    end

    def info(cat)
      FoodPageGenerator::CAT_BY_LABEL[cat]
    end

    def fmt(n)
      FoodText.fmt(n)
    end

    # 목록용 행: 오래된 순(연도 0=미상은 뒤로)
    def sort_rows(rows)
      rows.sort_by { |r| [r[3].to_i.zero? ? 9999 : r[3], r[0]] }
    end

    def stat_sentence(st, kw, year)
      s = +''
      if st['oldest']
        s << "가장 오래된 곳은 #{st['oldest'][1]}년에 인허가를 받은 #{st['oldest'][0]}이며, "
      end
      s << "평균 업력은 #{st['avgAge']}년입니다." if st['avgAge'].to_f > 0
      s << " 최근 3년(#{year - 3}년 이후) 새로 인허가를 받은 #{kw}은 #{st['new3']}곳"
      s << (st['avgArea'].to_i > 0 ? ", 평균 영업장 면적은 #{st['avgArea']}㎡(100㎡ 이상 #{st['big']}곳)입니다." : '입니다.')
      s << " 전화번호가 공공데이터에 등록된 곳은 #{st['tel']}곳입니다."
      s
    end

    # 여러 동(cat 레코드)의 통계 합산
    def merge_stats(cat_recs)
      n = cat_recs.sum { |c| c['n'] }
      dated = cat_recs.select { |c| c['avgAge'].to_f > 0 }
      age_n = dated.sum { |c| c['n'] }
      oldest = cat_recs.map { |c| c['oldest'] }.compact.min_by { |o| [o[1], o[0]] }
      areas = cat_recs.select { |c| c['avgArea'].to_i > 0 }
      area_n = areas.sum { |c| c['n'] }
      {
        'n' => n, 'tel' => cat_recs.sum { |c| c['tel'] },
        'avgAge' => age_n.zero? ? 0 : (dated.sum { |c| c['avgAge'].to_f * c['n'] } / age_n).round(1),
        'oldest' => oldest, 'new3' => cat_recs.sum { |c| c['new3'] },
        'avgArea' => area_n.zero? ? 0 : (areas.sum { |c| c['avgArea'].to_f * c['n'] } / area_n).round,
        'big' => cat_recs.sum { |c| c['big'] }
      }
    end
  end

  class DoPage < FoodBasePage
    def initialize(site, do_short, d_list, by_sg, cats, do_cat, year)
      setup(site, "region/#{do_short}", 'do')
      total = d_list.sum { |d| d['total'] }
      sg_rows = by_sg.map { |sg, l| { 'name' => sg, 'label' => FoodText.sg_name(do_short, sg), 'slug' => l.first['sgSlug'], 'count' => l.sum { |d| d['total'] } } }
                     .sort_by { |h| [-h['count'], h['name']] }
      data['doShort'] = do_short
      data['totalCount'] = fmt(total)
      data['sgList'] = sg_rows
      data['catChips'] = cats.map { |c| i = info(c); { 'label' => c, 'slug' => i['slug'], 'icon' => i['icon'], 'count' => fmt(do_cat[[do_short, c]]) } }.reject { |h| h['count'] == '0' }
      top = sg_rows.first(3).map { |h| h['label'] }
      data['summary'] = "#{do_short}에는 영업 중인 식당·카페·빵집이 모두 #{fmt(total)}곳 등록되어 있습니다. #{top.join('·')} 순으로 많고, #{sg_rows.size}개 시군구의 동네별·종류별 목록을 볼 수 있습니다."
      seo("#{do_short} 맛집·식당 #{fmt(total)}곳 - 시군구별·종류별 목록", "#{do_short} 맛집과 식당 #{fmt(total)}곳을 시군구·동네·종류별로 확인하세요. 치킨·중국집·분식·고깃집·카페 등 영업 중인 식당 주소와 전화번호.")
      make_faq([
        ["#{do_short}에는 식당이 몇 곳 있나요?", "행정안전부 인허가 데이터에서 영업/정상 상태로 등록된 식당·카페·빵집은 #{do_short}에 모두 #{fmt(total)}곳입니다. 폐업 신고 반영에는 시차가 있습니다."],
        ["#{do_short}에서 식당이 가장 많은 시군구는 어디인가요?", "#{sg_rows.first['label']}에 #{fmt(sg_rows.first['count'])}곳으로 가장 많고, 다음은 #{sg_rows[1] ? sg_rows[1]['label'] : '-'}입니다."]
      ])
    end
  end

  class SigunguPage < FoodBasePage
    def initialize(site, do_short, sg, sg_slug, sg_list, cats, sg_cat, sg_cat_dongs, year)
      setup(site, "region/#{do_short}/#{sg_slug}", 'sigungu')
      label = FoodText.sg_name(do_short, sg)
      total = sg_list.sum { |d| d['total'] }
      dong_rows = sg_list.sort_by { |d| [-d['total'], d['dong']] }.map { |d| { 'name' => d['dong'], 'count' => d['total'] } }
      chips = cats.map { |c| n = sg_cat[[do_short, sg, c]]; i = info(c); { 'label' => c, 'slug' => i['slug'], 'icon' => i['icon'], 'count' => fmt(n), 'n' => n } }.reject { |h| h['n'].zero? }
      data['doShort'] = do_short
      data['sigungu'] = sg
      data['sgSlug'] = sg_slug
      data['sgLabel'] = label
      data['totalCount'] = fmt(total)
      data['dongList'] = dong_rows
      data['catChips'] = chips
      top3 = chips.sort_by { |h| -h['n'] }.first(3)
      data['summary'] = "#{label}에는 영업 중인 식당·카페·빵집이 모두 #{fmt(total)}곳 등록되어 있습니다. 가장 많은 종류는 #{top3.map { |h| "#{h['label']}(#{h['count']}곳)" }.join(', ')}이고, 식당이 가장 많은 동네는 #{dong_rows.first(3).map { |h| h['name'] }.join('·')}입니다."
      seo("#{label} 맛집·식당 #{fmt(total)}곳 - 동네별·종류별 목록", "#{label} 맛집과 식당 #{fmt(total)}곳을 동네·종류별로 확인하세요. #{top3.map { |h| h['label'] }.join('·')} 등 영업 중인 식당 주소와 전화번호.")
      make_faq([
        ["#{label}에는 식당이 몇 곳 있나요?", "공공 인허가 데이터에서 영업/정상 상태로 등록된 식당·카페·빵집은 #{fmt(total)}곳입니다."],
        ["#{label}에서 식당이 가장 많은 동네는 어디인가요?", "#{dong_rows.first['name']}에 #{fmt(dong_rows.first['count'])}곳으로 가장 많고, 다음은 #{dong_rows[1] ? dong_rows[1]['name'] : '-'}입니다."],
        ["#{label}에서 가장 많은 식당 종류는 무엇인가요?", "#{top3.first['label']}이(가) #{top3.first['count']}곳으로 가장 많습니다."]
      ])
    end
  end

  class DongPage < FoodBasePage
    def initialize(site, d, sg_list, cats, sg_cat_dongs, year)
      do_short, sg, sg_slug, dong = d['do'], d['sg'], d['sgSlug'], d['dong']
      setup(site, "region/#{do_short}/#{sg_slug}/#{dong}", 'dong')
      label = FoodText.sg_name(do_short, sg)
      total = d['total']
      groups = d['cats'].map do |c|
        i = info(c['cat'])
        { 'cat' => c['cat'], 'slug' => i['slug'], 'icon' => i['icon'], 'kw' => i['kw'], 'count' => c['n'], 'items' => c['rows'].first(3), 'hubLink' => c['n'] >= FoodPageGenerator::MIN_PAGE }
      end
      groups.sort_by! { |g| [-g['count'], g['cat']] }
      top3 = groups.first(3)
      neighbors = sg_list.reject { |x| x['dong'] == dong }.sort_by { |x| [-x['total'], x['dong']] }.first(FoodPageGenerator::NEIGHBORS).map { |x| { 'name' => x['dong'], 'count' => x['total'] } }
      oldest = d['cats'].map { |c| c['oldest'] && [c['oldest'][0], c['oldest'][1], c['cat']] }.compact.min_by { |o| [o[1], o[0]] }
      new3 = d['cats'].sum { |c| c['new3'] }
      rank = sg_list.sort_by { |x| [-x['total'], x['dong']] }.index { |x| x['dong'] == dong }.to_i + 1

      data['doShort'] = do_short
      data['sigungu'] = sg
      data['sgSlug'] = sg_slug
      data['sgLabel'] = label
      data['dong'] = dong
      data['totalCount'] = fmt(total)
      data['groups'] = groups
      data['neighbors'] = neighbors
      s = +"#{label} #{dong}에는 영업 중인 식당·카페·빵집이 모두 #{fmt(total)}곳 등록되어 있습니다. #{label} #{sg_list.size}개 동네 중 #{rank == 1 ? '가장 많습니다' : "#{rank}번째로 많습니다"}. "
      s << "종류별로는 #{top3.map { |g| "#{g['cat']} #{g['count']}곳" }.join(', ')} 순입니다."
      s << " 도로명으로는 #{d['roads'].map { |r| "#{r[0]}(#{r[1]}곳)" }.join(', ')} 일대에 많습니다." unless d['roads'].empty?
      s << " 가장 오래된 곳은 #{oldest[1]}년에 인허가를 받은 #{oldest[0]}(#{oldest[2]})이고, 최근 3년(#{year - 3}년 이후) 새로 인허가를 받은 곳은 #{new3}곳입니다." if oldest
      data['summary'] = s
      seo("#{label} #{dong} 맛집 #{fmt(total)}곳 - #{top3.map { |g| g['cat'] }.join('·')} 식당 목록", "#{label} #{dong} 맛집·식당 #{fmt(total)}곳. #{top3.map { |g| "#{g['cat']} #{g['count']}곳" }.join(', ')}. 주소와 전화번호, 오래된 순 목록을 확인하세요.")
      make_faq([
        ["#{dong}에는 식당이 몇 곳 있나요?", "공공 인허가 데이터에서 영업/정상 상태로 등록된 식당·카페·빵집은 #{label} #{dong}에 #{fmt(total)}곳입니다. 폐업 신고 반영에는 시차가 있으니 방문 전 전화로 확인하세요."],
        ["#{dong}에서 가장 많은 식당 종류는 무엇인가요?", "#{top3.first['cat']}이(가) #{top3.first['count']}곳으로 가장 많고#{top3[1] ? ", 다음은 #{top3[1]['cat']} #{top3[1]['count']}곳" : ''}입니다."],
        ["#{dong} 식당의 전화번호는 어떻게 확인하나요?", "각 종류별 목록(#{top3.map { |g| g['cat'] }.join('·')} 등)에서 공공데이터에 등록된 전화번호와 주소를 볼 수 있고, 지도 버튼으로 카카오맵에서 위치를 확인할 수 있습니다."]
      ])
    end
  end

  class CatListPage < FoodBasePage
    def initialize(site, level, cat, do_short, sg, sg_slug, d, sg_list, sg_cat_dongs, n, year)
      i = info(cat)
      kw = i['kw']
      label = FoodText.sg_name(do_short, sg)
      dir = level == 'dong' ? "cat/#{i['slug']}/#{do_short}/#{sg_slug}/#{d['dong']}" : "cat/#{i['slug']}/#{do_short}/#{sg_slug}"
      setup(site, dir, 'cat_list')
      data['catSlug'] = i['slug']
      data['catLabel'] = cat
      data['catIcon'] = i['icon']
      data['catKw'] = kw
      data['doShort'] = do_short
      data['sigungu'] = sg
      data['sgSlug'] = sg_slug
      data['sgLabel'] = label
      data['level'] = level
      data['about'] = i['about']
      data['tips'] = i['tips']
      ranked = sg_cat_dongs[[do_short, sg, cat]]
      if level == 'dong'
        dong = d['dong']
        rec = d['cats'].find { |c| c['cat'] == cat }
        rows = rec['rows']
        data['dong'] = dong
        data['totalCount'] = fmt(n)
        data['items'] = rows
        data['truncated'] = n > rows.size
        data['shown'] = rows.size
        rank = ranked.index { |x| x[0] == dong }.to_i + 1
        cat_rank = d['cats'].sort_by { |c| [-c['n'], c['cat']] }.index { |c| c['cat'] == cat }.to_i + 1
        pct = d['total'].zero? ? 0 : (n * 100.0 / d['total']).round
        top = ranked.first
        s = +"#{label} #{dong}에는 영업 중인 #{kw}이 #{fmt(n)}곳 등록되어 있습니다. #{label}에서는 #{rank == 1 ? "#{kw}이 가장 많은 동네이고" : "#{rank}번째로 #{kw}이 많은 동네이고"}"
        s << (top && top[0] != dong ? "(1위 #{top[0]} #{fmt(top[1])}곳), " : ', ')
        s << "#{dong} 전체 식당 #{fmt(d['total'])}곳 중 #{pct}%로 #{cat_rank}번째로 많은 종류입니다. "
        s << stat_sentence(rec, kw, year)
        data['summary'] = s
        data['sibCats'] = d['cats'].reject { |c| c['cat'] == cat }.sort_by { |c| [-c['n'], c['cat']] }.first(8).map { |c| ci = info(c['cat']); { 'label' => c['cat'], 'slug' => ci['slug'], 'icon' => ci['icon'], 'count' => c['n'], 'hub' => c['n'] >= FoodPageGenerator::MIN_PAGE } }
        data['neighbors'] = ranked.reject { |x| x[0] == dong }.first(10).map { |x| { 'name' => x[0], 'count' => x[1], 'hub' => x[1] >= FoodPageGenerator::MIN_PAGE } }
        seo("#{label} #{dong} #{kw} #{fmt(n)}곳 - 맛집 주소·전화번호", "#{label} #{dong} #{kw} #{fmt(n)}곳의 주소와 전화번호를 오래된 순으로 확인하세요. #{rec['oldest'] ? "가장 오래된 곳은 #{rec['oldest'][1]}년 인허가 #{rec['oldest'][0]}." : ''}")
        make_faq([
          ["#{dong}에는 #{kw}이 몇 곳 있나요?", "공공 인허가 데이터에서 영업/정상 상태로 등록된 #{kw}은 #{label} #{dong}에 #{fmt(n)}곳입니다. 폐업 신고 반영에는 시차가 있으니 방문 전 전화로 확인하세요."],
          ["#{dong}에서 가장 오래된 #{kw}은 어디인가요?", rec['oldest'] ? "공공데이터상 인허가일이 가장 빠른 곳은 #{rec['oldest'][1]}년에 인허가를 받은 #{rec['oldest'][0]}입니다. 상호나 운영자가 바뀌었을 수 있습니다." : "인허가일 정보가 없어 확인할 수 없습니다."],
          ["#{dong} #{kw} 목록은 어떤 순서인가요?", "인허가일이 오래된 순서이며, 전화번호와 영업장 면적은 공공데이터에 등록된 경우에만 표시합니다. 최대 #{rows.size}곳을 보여드립니다."]
        ])
      else
        recs = sg_list.map { |x| x['cats'].find { |c| c['cat'] == cat } }.compact
        st = merge_stats(recs)
        rows = sort_rows(recs.flat_map { |c| c['rows'].first(2) }).first(FoodPageGenerator::LIST_CAP)
        data['totalCount'] = fmt(n)
        data['items'] = rows
        data['truncated'] = false
        data['shown'] = rows.size
        data['dongList'] = ranked.first(40).map { |dn, c| { 'name' => dn, 'count' => c, 'hub' => c >= FoodPageGenerator::MIN_PAGE } }
        top = ranked.first(3).map { |dn, _| dn }
        s = +"#{label}에는 영업 중인 #{kw}이 #{fmt(n)}곳 등록되어 있습니다. #{top.join('·')} 일대에 많습니다. "
        s << stat_sentence(st, kw, year)
        data['summary'] = s
        seo("#{label} #{kw} #{fmt(n)}곳 - 동네별 맛집 목록", "#{label} #{kw} #{fmt(n)}곳을 동네별로 확인하세요. #{top.join('·')} 일대에 많고 오래된 곳부터 주소·전화번호를 볼 수 있습니다.")
        make_faq([
          ["#{label}에는 #{kw}이 몇 곳 있나요?", "공공 인허가 데이터에서 영업/정상 상태로 등록된 #{kw}은 #{fmt(n)}곳입니다."],
          ["#{label}에서 #{kw}이 가장 많은 동네는 어디인가요?", "#{ranked.first[0]}에 #{fmt(ranked.first[1])}곳으로 가장 많고#{ranked[1] ? ", 다음은 #{ranked[1][0]} #{fmt(ranked[1][1])}곳" : ''}입니다."]
        ])
      end
    end
  end

  class CatDoPage < FoodBasePage
    def initialize(site, cat, do_short, by_sg, sg_cat, n, year)
      i = info(cat)
      kw = i['kw']
      setup(site, "cat/#{i['slug']}/#{do_short}", 'cat_do')
      sg_rows = by_sg.map { |sg, l| { 'name' => sg, 'label' => FoodText.sg_name(do_short, sg), 'slug' => l.first['sgSlug'], 'count' => sg_cat[[do_short, sg, cat]] } }
                     .reject { |h| h['count'].zero? }.sort_by { |h| [-h['count'], h['name']] }
      recs = by_sg.values.flatten.map { |d| d['cats'].find { |c| c['cat'] == cat } }.compact
      st = merge_stats(recs)
      data['catSlug'] = i['slug']
      data['catLabel'] = cat
      data['catIcon'] = i['icon']
      data['catKw'] = kw
      data['doShort'] = do_short
      data['totalCount'] = fmt(n)
      data['sgList'] = sg_rows
      data['about'] = i['about']
      data['tips'] = i['tips']
      data['summary'] = "#{do_short}에는 영업 중인 #{kw}이 #{fmt(n)}곳 등록되어 있습니다. #{sg_rows.first(3).map { |h| h['label'] }.join('·')} 순으로 많습니다. " + stat_sentence(st, kw, year)
      seo("#{do_short} #{kw} #{fmt(n)}곳 - 시군구별 맛집 목록", "#{do_short} #{kw} #{fmt(n)}곳을 시군구·동네별로 확인하세요. #{sg_rows.first(3).map { |h| h['label'] }.join('·')} 순으로 많습니다.")
      make_faq([
        ["#{do_short}에는 #{kw}이 몇 곳 있나요?", "공공 인허가 데이터에서 영업/정상 상태로 등록된 #{kw}은 #{do_short}에 #{fmt(n)}곳입니다."],
        ["#{do_short}에서 #{kw}이 가장 많은 시군구는 어디인가요?", "#{sg_rows.first['label']}에 #{fmt(sg_rows.first['count'])}곳으로 가장 많습니다."]
      ])
    end
  end

  class CatPage < FoodBasePage
    def initialize(site, cat, by_do, do_cat, n, year)
      i = info(cat)
      kw = i['kw']
      setup(site, "cat/#{i['slug']}", 'cat')
      do_rows = by_do.keys.map { |d| { 'name' => d, 'count' => do_cat[[d, cat]] } }.reject { |h| h['count'].zero? }.sort_by { |h| [-h['count'], h['name']] }
      recs = by_do.values.flatten.map { |d| d['cats'].find { |c| c['cat'] == cat } }.compact
      st = merge_stats(recs)
      data['catSlug'] = i['slug']
      data['catLabel'] = cat
      data['catIcon'] = i['icon']
      data['catKw'] = kw
      data['totalCount'] = fmt(n)
      data['doList'] = do_rows
      data['about'] = i['about']
      data['tips'] = i['tips']
      data['summary'] = "전국에는 영업 중인 #{kw}이 #{fmt(n)}곳 등록되어 있습니다. #{do_rows.first(3).map { |h| h['name'] }.join('·')} 순으로 많습니다. " + stat_sentence(st, kw, year)
      seo("전국 #{kw} #{fmt(n)}곳 - 지역별 맛집 찾기", "전국 #{kw} #{fmt(n)}곳을 시도·시군구·동네별로 찾아보세요. 주소와 전화번호, 오래된 순 목록을 공공데이터로 확인할 수 있습니다.")
      make_faq([
        ["전국에는 #{kw}이 몇 곳 있나요?", "공공 인허가 데이터에서 영업/정상 상태로 등록된 #{kw}은 전국에 #{fmt(n)}곳입니다."],
        ["#{kw}이 가장 많은 지역은 어디인가요?", "#{do_rows.first['name']}에 #{fmt(do_rows.first['count'])}곳으로 가장 많습니다."]
      ])
    end
  end

  class CatIndexPage < FoodBasePage
    def initialize(site, cats, cat_total)
      setup(site, 'cat', 'cat_index')
      data['catRows'] = cats.map { |c| i = info(c); { 'label' => c, 'slug' => i['slug'], 'icon' => i['icon'], 'count' => fmt(cat_total[c]) } }
      seo('종류별 맛집 찾기 - 치킨·중국집·분식·고깃집·카페', '치킨, 피자, 족발, 국밥, 국수, 고깃집, 중국집, 일식, 횟집, 분식, 양식, 뷔페, 패스트푸드, 호프, 카페, 베이커리 등 종류별로 전국 식당을 찾아보세요.')
    end
  end

  # 사이트맵: 5만 건 한도 때문에 40,000건씩 분할 + 인덱스
  class FoodSitemapGenerator < Generator
    safe true
    priority :lowest
    CHUNK = 40_000

    def generate(site)
      urls = site.pages.reject { |p| p.url.to_s.end_with?('.json', '.xml', '.txt', '.js', '.css') || p.url.to_s == '/404.html' || p.data['sitemap'] == false }
                       .map { |p| p.url }.uniq
      base = site.config['url'].to_s
      chunks = urls.each_slice(CHUNK).to_a
      chunks.each_with_index do |c, idx|
        body = +"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<urlset xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">\n"
        c.each { |u| body << "  <url><loc>#{base}#{u}</loc></url>\n" }
        body << "</urlset>\n"
        site.pages << raw_page(site, "sitemap-#{idx + 1}.xml", body)
      end
      index = +"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<sitemapindex xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">\n"
      chunks.each_index { |idx| index << "  <sitemap><loc>#{base}/sitemap-#{idx + 1}.xml</loc></sitemap>\n" }
      index << "</sitemapindex>\n"
      site.pages << raw_page(site, 'sitemap.xml', index)
      Jekyll.logger.info 'FoodSitemap:', "#{urls.size}개 URL → #{chunks.size}개 사이트맵"
    end

    private

    def raw_page(site, name, content)
      pg = PageWithoutAFile.new(site, site.source, '', name)
      pg.content = content
      pg.data['layout'] = nil
      pg.data['sitemap'] = false
      pg
    end
  end
end
